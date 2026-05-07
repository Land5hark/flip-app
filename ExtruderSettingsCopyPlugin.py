import os

from UM.Extension import Extension
from UM.Application import Application
from UM.Logger import Logger
from UM.i18n import i18nCatalog

from .SettingsCopyService import SettingsCopyService

catalog = i18nCatalog("cura")


class ExtruderSettingsCopyPlugin(Extension):
    def __init__(self) -> None:
        super().__init__()
        self._service: SettingsCopyService = SettingsCopyService()
        self._dialog = None

        self.setMenuName(catalog.i18nc("@item:inmenu", "Extruder Tools"))
        self.addMenuItem(
            catalog.i18nc("@item:inmenu", "Copy Extruder Settings…"),
            self._openDialog,
        )

    def _openDialog(self) -> None:
        if self._dialog is None:
            qml_path = os.path.join(
                os.path.dirname(__file__), "qml", "CopyExtruderSettingsDialog.qml"
            )
            self._dialog = Application.getInstance().createQmlComponent(
                qml_path,
                {"settingsCopyService": self._service},
            )
            if self._dialog is None:
                Logger.log("e", "[CopyExtruderSettings] Failed to create QML dialog.")
                return
        self._dialog.show()
