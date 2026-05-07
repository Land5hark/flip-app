from typing import Any, Dict, List, Optional, Set, Tuple

from PyQt6.QtCore import QObject, pyqtSignal, pyqtSlot

from UM.Logger import Logger

try:
    from cura.CuraApplication import CuraApplication
    _HAS_CURA = True
except ImportError:  # running tests outside Cura
    from UM.Application import Application as CuraApplication  # type: ignore
    _HAS_CURA = False


# Settings that should never be copied because they encode hardware geometry or
# G-code sequences that are extruder-specific by nature.
EXCLUDED_SETTING_KEYS: Set[str] = {
    "machine_extruder_start_code",
    "machine_extruder_end_code",
    "extruder_prime_pos_x",
    "extruder_prime_pos_y",
    "extruder_prime_pos_z",
    "machine_nozzle_offset_x",
    "machine_nozzle_offset_y",
    "machine_extruder_cooling_fan_number",
}

# Maps Cura's internal top-level category key → human-readable label shown in the UI.
CATEGORY_DISPLAY_NAMES: Dict[str, str] = {
    "resolution": "Resolution",
    "shell": "Walls / Shell",
    "top_bottom": "Top / Bottom",
    "infill": "Infill",
    "material": "Material / Temperature",
    "speed": "Speed",
    "travel": "Travel",
    "cooling": "Cooling",
    "support": "Support",
    "platform_adhesion": "Adhesion",
    "experimental": "Experimental",
    "meshfix": "Mesh Fixes",
    "blackmagic": "Special Modes",
}


class SettingsCopyService(QObject):
    # Emitted after copySettings() completes.
    # Args: copied, skipped, failed, issues (list of {key, reason} dicts)
    copyFinished = pyqtSignal(int, int, int, list)

    def __init__(self, parent: Optional[QObject] = None) -> None:
        super().__init__(parent)

    # ------------------------------------------------------------------
    # Slots called from QML
    # ------------------------------------------------------------------

    @pyqtSlot(result=list)
    def getExtruderNames(self) -> List[str]:
        global_stack = self._global_stack()
        if not global_stack:
            return []
        names: List[str] = []
        for i, stack in enumerate(global_stack.extruderList):
            mat = "Unknown"
            try:
                mat = stack.material.getMetaDataEntry("material", "Unknown")
            except Exception:
                pass
            names.append(f"Extruder {i + 1}  ({mat})")
        return names

    @pyqtSlot(result=list)
    def getCategories(self) -> List[Dict[str, str]]:
        return [{"key": k, "name": v} for k, v in CATEGORY_DISPLAY_NAMES.items()]

    @pyqtSlot(int, int, list, result="QVariantMap")
    def buildPreview(
        self,
        source_index: int,
        target_index: int,
        selected_categories: List[str],
    ) -> Dict[str, Any]:
        """Return a preview dict describing what would be copied without writing anything."""
        try:
            stacks = self._resolve_stacks(source_index, target_index)
            if stacks is None:
                return {"error": "Could not retrieve extruder stacks."}
            source_stack, target_stack = stacks

            to_copy, to_skip = self._classify(source_stack, target_stack, selected_categories)
            warnings = self._build_warnings(source_stack, target_stack)
            cats = self._affected_categories(source_stack, to_copy)

            return {
                "to_copy_count": len(to_copy),
                "to_skip_count": len(to_skip),
                "warnings": warnings,
                "categories_affected": cats,
            }
        except Exception as exc:
            Logger.logException("e", "[CopyExtruderSettings] Error building preview")
            return {"error": str(exc)}

    @pyqtSlot(int, int, list)
    def copySettings(
        self,
        source_index: int,
        target_index: int,
        selected_categories: List[str],
    ) -> None:
        """Write source extruder user-overrides to the target extruder's user-changes container."""
        try:
            stacks = self._resolve_stacks(source_index, target_index)
            if stacks is None:
                self.copyFinished.emit(
                    0, 0, 1, [{"key": "-", "reason": "Could not retrieve extruder stacks"}]
                )
                return

            source_stack, target_stack = stacks
            to_copy, to_skip = self._classify(source_stack, target_stack, selected_categories)

            src_user = source_stack.userChanges
            tgt_user = target_stack.userChanges

            Logger.log(
                "i",
                f"[CopyExtruderSettings] Copying {len(to_copy)} settings "
                f"from extruder {source_index} → extruder {target_index}",
            )

            copied = 0
            failed: List[Dict[str, str]] = []

            for key in to_copy:
                try:
                    value = src_user.getProperty(key, "value")
                    tgt_user.setProperty(key, "value", value)
                    copied += 1
                except Exception as exc:
                    Logger.log("w", f"[CopyExtruderSettings] Failed to copy '{key}': {exc}")
                    failed.append({"key": key, "reason": str(exc)})

            skipped_items = [{"key": k, "reason": r} for k, r in to_skip]
            all_issues = failed + skipped_items

            Logger.log(
                "i",
                f"[CopyExtruderSettings] Done — "
                f"copied={copied}, skipped={len(to_skip)}, failed={len(failed)}",
            )
            self.copyFinished.emit(copied, len(to_skip), len(failed), all_issues)

        except Exception as exc:
            Logger.logException("e", "[CopyExtruderSettings] Unexpected error during copy")
            self.copyFinished.emit(0, 0, 1, [{"key": "-", "reason": str(exc)}])

    # ------------------------------------------------------------------
    # Internal helpers
    # ------------------------------------------------------------------

    def _global_stack(self):
        return CuraApplication.getInstance().getGlobalContainerStack()

    def _resolve_stacks(self, source_index: int, target_index: int):
        global_stack = self._global_stack()
        if global_stack is None:
            Logger.log("e", "[CopyExtruderSettings] No active machine.")
            return None
        extruders = global_stack.extruderList
        if source_index >= len(extruders) or target_index >= len(extruders):
            Logger.log(
                "e",
                f"[CopyExtruderSettings] Invalid extruder indices: "
                f"{source_index}, {target_index} (have {len(extruders)}).",
            )
            return None
        return extruders[source_index], extruders[target_index]

    def _classify(
        self,
        source_stack,
        target_stack,
        selected_categories: List[str],
    ) -> Tuple[List[str], List[Tuple[str, str]]]:
        """Partition user-override keys into (to_copy, to_skip) lists."""
        src_user = source_stack.userChanges
        all_keys = src_user.getAllKeys()
        filter_by_category = bool(selected_categories)

        to_copy: List[str] = []
        to_skip: List[Tuple[str, str]] = []

        for key in all_keys:
            if key in EXCLUDED_SETTING_KEYS:
                to_skip.append((key, "hardware-specific, excluded by default"))
                continue

            try:
                settable = source_stack.getProperty(key, "settable_per_extruder")
                if not settable:
                    to_skip.append((key, "not settable per extruder"))
                    continue
            except Exception as exc:
                to_skip.append((key, f"scope check failed: {exc}"))
                continue

            if filter_by_category:
                cat = self._category_of(source_stack, key)
                if cat not in selected_categories:
                    to_skip.append((key, f"category '{cat}' not selected"))
                    continue

            try:
                if not target_stack.definition.findDefinitions(key=key):
                    to_skip.append((key, "setting absent from target extruder definition"))
                    continue
            except Exception as exc:
                to_skip.append((key, f"target definition lookup failed: {exc}"))
                continue

            to_copy.append(key)

        return to_copy, to_skip

    def _category_of(self, stack, key: str) -> Optional[str]:
        """Walk the definition parent chain to find the top-level category key."""
        try:
            defs = stack.definition.findDefinitions(key=key)
            if not defs:
                return None
            node = defs[0].parent
            while node is not None and node.parent is not None:
                node = node.parent
            return node.key if node else None
        except Exception:
            return None

    def _affected_categories(self, source_stack, keys: List[str]) -> List[str]:
        seen: Set[str] = set()
        result: List[str] = []
        for key in keys:
            cat = self._category_of(source_stack, key)
            if cat and cat not in seen:
                seen.add(cat)
                result.append(CATEGORY_DISPLAY_NAMES.get(cat, cat))
        return result

    def _build_warnings(self, source_stack, target_stack) -> List[str]:
        warnings: List[str] = []
        try:
            src_nozzle = source_stack.getProperty("machine_nozzle_size", "value")
            tgt_nozzle = target_stack.getProperty("machine_nozzle_size", "value")
            if src_nozzle != tgt_nozzle:
                warnings.append(
                    f"Nozzle size mismatch: source = {src_nozzle} mm, target = {tgt_nozzle} mm."
                )
        except Exception:
            pass
        try:
            src_mat = source_stack.material.getMetaDataEntry("material", "")
            tgt_mat = target_stack.material.getMetaDataEntry("material", "")
            if src_mat and tgt_mat and src_mat != tgt_mat:
                warnings.append(
                    f"Material mismatch: source uses '{src_mat}', target uses '{tgt_mat}'."
                )
        except Exception:
            pass
        return warnings
