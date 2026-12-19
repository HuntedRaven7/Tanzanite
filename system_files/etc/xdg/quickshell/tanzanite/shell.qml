import QtQuick
import Quickshell
import Quickshell.Wayland

// Minimal Umbriel-compatible status bar. The namespace is matched by the
// layer rule in /etc/tanzanite/umbriel/config.toml.
ShellRoot {
    PanelWindow {
        anchors {
            top: true
            left: true
            right: true
        }

        implicitHeight: 28
        color: "#cc101418"
        exclusiveZone: 28

        WlrLayershell.namespace: "tanzanite-bar"
        WlrLayershell.layer: WlrLayer.Top

        Text {
            anchors.centerIn: parent
            text: "Tanzanite"
            color: "#eeeeee"
        }
    }
}
