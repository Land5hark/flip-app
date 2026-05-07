// Copy Extruder Settings dialog — three-page wizard:
//   0 = source/target selection + category filter
//   1 = preview / confirmation
//   2 = results summary

import QtQuick 2.15
import QtQuick.Controls 2.15
import QtQuick.Layouts 1.15

import UM 1.5 as UM

UM.Dialog {
    id: root

    title: "Copy Extruder Settings"
    width: 520
    minimumHeight: 520

    // ── State ────────────────────────────────────────────────────────────────
    property int  page:          0
    property var  previewData:   null
    property var  resultData:    null
    property var  allCategories: []
    property string pageError:   ""

    // Populated once from service on each open so that material names are fresh.
    property var extruderNames: []

    // ── Lifecycle ─────────────────────────────────────────────────────────────
    onVisibleChanged: {
        if (!visible) return
        page          = 0
        pageError     = ""
        previewData   = null
        resultData    = null
        allCategories = settingsCopyService.getCategories()
        extruderNames = settingsCopyService.getExtruderNames()
        sourceCombo.currentIndex = 0
        targetCombo.currentIndex = extruderNames.length > 1 ? 1 : 0
    }

    // ── Signal handler ────────────────────────────────────────────────────────
    Connections {
        target: settingsCopyService
        function onCopyFinished(copied, skipped, failed, issues) {
            resultData = { copied: copied, skipped: skipped, failed: failed, issues: issues }
            page = 2
        }
    }

    // ── Helpers ───────────────────────────────────────────────────────────────
    function selectedCategories() {
        if (copyAllCheck.checked) return []
        var sel = []
        for (var i = 0; i < catRepeater.count; i++) {
            var item = catRepeater.itemAt(i)
            if (item && item.checked) sel.push(allCategories[i].key)
        }
        return sel
    }

    // ── Content ───────────────────────────────────────────────────────────────
    ColumnLayout {
        anchors.fill: parent
        spacing: UM.Theme.getSize("default_margin").height

        // ── PAGE 0: Select extruders & categories ─────────────────────────────
        ColumnLayout {
            visible: page === 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: UM.Theme.getSize("default_margin").height

            Label {
                text: "Copy user-configured settings from one extruder to another.\n" +
                      "Only explicit overrides are copied — inherited defaults are left untouched."
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
                color: UM.Theme.getColor("text")
                font: UM.Theme.getFont("default")
            }

            GridLayout {
                columns: 2
                columnSpacing: UM.Theme.getSize("default_margin").width
                rowSpacing:    UM.Theme.getSize("default_margin").height
                Layout.fillWidth: true

                Label {
                    text: "Source extruder:"
                    color: UM.Theme.getColor("text")
                    font: UM.Theme.getFont("default")
                }
                ComboBox {
                    id: sourceCombo
                    model: extruderNames
                    Layout.fillWidth: true
                }

                Label {
                    text: "Target extruder:"
                    color: UM.Theme.getColor("text")
                    font: UM.Theme.getFont("default")
                }
                ComboBox {
                    id: targetCombo
                    model: extruderNames
                    Layout.fillWidth: true
                }
            }

            Label {
                visible: extruderNames.length < 2
                text: "⚠ No multi-extruder machine is active. Load a dual-extruder profile first."
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
                color: UM.Theme.getColor("text")
                font: UM.Theme.getFont("default")
            }

            Label {
                visible: extruderNames.length >= 2 &&
                         sourceCombo.currentIndex === targetCombo.currentIndex
                text: "⚠ Source and target must be different extruders."
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
                color: UM.Theme.getColor("text")
                font: UM.Theme.getFont("default")
            }

            Label {
                visible: pageError !== ""
                text: "⚠ " + pageError
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
                color: UM.Theme.getColor("text")
                font: UM.Theme.getFont("default")
            }

            CheckBox {
                id: copyAllCheck
                text: "Copy all user-overridden settings (recommended)"
                checked: true
                font: UM.Theme.getFont("default")
            }

            GroupBox {
                visible: !copyAllCheck.checked
                title: "Filter by category"
                Layout.fillWidth: true

                ColumnLayout {
                    anchors.fill: parent
                    spacing: 2

                    RowLayout {
                        spacing: UM.Theme.getSize("narrow_margin").width

                        Button {
                            text: "Select all"
                            flat: true
                            onClicked: {
                                for (var i = 0; i < catRepeater.count; i++) {
                                    var it = catRepeater.itemAt(i)
                                    if (it) it.checked = true
                                }
                            }
                        }
                        Button {
                            text: "Deselect all"
                            flat: true
                            onClicked: {
                                for (var i = 0; i < catRepeater.count; i++) {
                                    var it = catRepeater.itemAt(i)
                                    if (it) it.checked = false
                                }
                            }
                        }
                    }

                    Repeater {
                        id: catRepeater
                        model: allCategories
                        delegate: CheckBox {
                            text: modelData.name
                            checked: true
                            font: UM.Theme.getFont("default")
                        }
                    }
                }
            }

            Item { Layout.fillHeight: true }
        }

        // ── PAGE 1: Preview / confirmation ────────────────────────────────────
        ColumnLayout {
            visible: page === 1
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: UM.Theme.getSize("default_margin").height

            Label {
                visible: previewData !== null && previewData.error === undefined
                text: previewData
                    ? previewData.to_copy_count + " settings will be copied from " +
                      sourceCombo.currentText + " to " + targetCombo.currentText + ".  " +
                      previewData.to_skip_count + " settings will be skipped."
                    : ""
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
                color: UM.Theme.getColor("text")
                font: UM.Theme.getFont("default")
            }

            Label {
                visible: previewData !== null && previewData.error !== undefined
                text: previewData ? "⚠ " + previewData.error : ""
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
                color: UM.Theme.getColor("text")
                font: UM.Theme.getFont("default")
            }

            Label {
                visible: previewData !== null &&
                         previewData.categories_affected !== undefined &&
                         previewData.categories_affected.length > 0
                text: previewData && previewData.categories_affected
                    ? "Categories: " + previewData.categories_affected.join(", ")
                    : ""
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
                color: UM.Theme.getColor("text")
                font: UM.Theme.getFont("default")
            }

            Repeater {
                model: previewData ? previewData.warnings : []
                delegate: Label {
                    text: "⚠ " + modelData
                    wrapMode: Text.WordWrap
                    Layout.fillWidth: true
                    color: UM.Theme.getColor("text")
                    font: UM.Theme.getFont("default")
                }
            }

            Rectangle {
                height: 1
                Layout.fillWidth: true
                color: UM.Theme.getColor("lining")
                visible: previewData !== null && previewData.error === undefined
            }

            Label {
                visible: previewData !== null && previewData.error === undefined
                text: "This will overwrite the target extruder's user overrides for the " +
                      "copied settings. Verify the preview above, then confirm."
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
                color: UM.Theme.getColor("text")
                font: UM.Theme.getFont("default")
            }

            Item { Layout.fillHeight: true }
        }

        // ── PAGE 2: Results ───────────────────────────────────────────────────
        ColumnLayout {
            visible: page === 2
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: UM.Theme.getSize("default_margin").height

            Label {
                text: resultData
                    ? "Copied " + resultData.copied + " settings from " +
                      sourceCombo.currentText + " to " + targetCombo.currentText + ".\n" +
                      "Skipped: " + resultData.skipped + "   •   Failed: " + resultData.failed
                    : ""
                wrapMode: Text.WordWrap
                Layout.fillWidth: true
                color: UM.Theme.getColor("text")
                font: UM.Theme.getFont("default_bold")
            }

            Label {
                visible: resultData !== null &&
                         resultData.issues !== undefined &&
                         resultData.issues.length > 0
                text: "Skipped / failed settings:"
                color: UM.Theme.getColor("text")
                font: UM.Theme.getFont("default")
            }

            ScrollView {
                visible: resultData !== null &&
                         resultData.issues !== undefined &&
                         resultData.issues.length > 0
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true

                ListView {
                    model: resultData ? resultData.issues : []
                    spacing: 2
                    delegate: Label {
                        width: ListView.view ? ListView.view.width : 0
                        text: modelData.key + ": " + modelData.reason
                        wrapMode: Text.WordWrap
                        color: UM.Theme.getColor("text_inactive")
                        font.pixelSize: UM.Theme.getFont("default").pixelSize - 1
                    }
                }
            }

            Item { Layout.fillHeight: true }
        }

        // ── Divider ───────────────────────────────────────────────────────────
        Rectangle {
            height: 1
            Layout.fillWidth: true
            color: UM.Theme.getColor("lining")
        }

        // ── Button row ────────────────────────────────────────────────────────
        RowLayout {
            Layout.fillWidth: true
            spacing: UM.Theme.getSize("default_margin").width

            Button {
                visible: page !== 2
                text: page === 0 ? "Cancel" : "Back"
                onClicked: {
                    if (page === 0) {
                        root.hide()
                    } else {
                        page = 0
                        pageError = ""
                    }
                }
            }

            Item { Layout.fillWidth: true }

            Button {
                text: page === 0 ? "Preview →"
                    : page === 1 ? "Copy to Target Extruder"
                    :              "Close"
                highlighted: true
                enabled: page !== 0 || (
                    extruderNames.length >= 2 &&
                    sourceCombo.currentIndex !== targetCombo.currentIndex
                )
                onClicked: {
                    if (page === 0) {
                        var preview = settingsCopyService.buildPreview(
                            sourceCombo.currentIndex,
                            targetCombo.currentIndex,
                            selectedCategories()
                        )
                        previewData = preview
                        if (preview && preview.error !== undefined) {
                            pageError = preview.error
                        } else {
                            pageError = ""
                            page = 1
                        }
                    } else if (page === 1) {
                        settingsCopyService.copySettings(
                            sourceCombo.currentIndex,
                            targetCombo.currentIndex,
                            selectedCategories()
                        )
                    } else {
                        root.hide()
                    }
                }
            }
        }
    }
}
