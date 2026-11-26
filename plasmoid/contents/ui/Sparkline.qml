import QtQuick
import QtQuick.Layouts
import org.kde.plasma.components as PC3
import org.kde.kirigami as Kirigami

Rectangle {
    id: spark

    property var series: []     // list of arrays of numbers (NaN = gap)
    property var colors: []
    property var names: []
    property string unit
    property int sampleSeconds: 5

    radius: Kirigami.Units.cornerRadius
    color: Qt.alpha(Kirigami.Theme.textColor, 0.05)
    border.color: Qt.alpha(Kirigami.Theme.textColor, 0.08)

    readonly property var range: {
        let lo = Infinity, hi = -Infinity;
        for (const s of series)
            for (const v of s)
                if (!isNaN(v)) { lo = Math.min(lo, v); hi = Math.max(hi, v); }
        if (lo === Infinity) return [0, 1];
        const pad = Math.max(1, (hi - lo) * 0.15);
        return [Math.floor(lo - pad), Math.ceil(hi + pad)];
    }
    readonly property int samples: series.length ? Math.max(...series.map(s => s.length)) : 0

    onSeriesChanged: canvas.requestPaint()
    onColorsChanged: canvas.requestPaint()

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Kirigami.Units.smallSpacing * 2
        spacing: Kirigami.Units.smallSpacing

        RowLayout {
            Layout.fillWidth: true
            spacing: Kirigami.Units.largeSpacing
            Repeater {
                model: spark.names.length
                RowLayout {
                    spacing: Kirigami.Units.smallSpacing
                    Rectangle {
                        width: Kirigami.Units.gridUnit * 0.6; height: 3; radius: 1
                        color: spark.colors[index] || Kirigami.Theme.textColor
                    }
                    PC3.Label {
                        text: spark.names[index]
                        font: Kirigami.Theme.smallFont
                        opacity: 0.8
                    }
                }
            }
            Item { Layout.fillWidth: true }
            PC3.Label {
                font: Kirigami.Theme.smallFont
                opacity: 0.6
                text: spark.samples > 1
                      ? i18n("last %1 min", Math.max(1, Math.round((spark.samples - 1) * spark.sampleSeconds / 60)))
                      : ""
            }
        }

        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            Canvas {
                id: canvas
                anchors.fill: parent
                anchors.rightMargin: axis.width + Kirigami.Units.smallSpacing
                onWidthChanged: requestPaint()
                onHeightChanged: requestPaint()

                onPaint: {
                    const ctx = getContext("2d");
                    ctx.reset();
                    const lo = spark.range[0], hi = spark.range[1];
                    const n = 120;  // fixed time axis: newest sample on the right
                    const x = i => width - (n - 1 - i) * width / (n - 1);
                    const y = v => height - (v - lo) / (hi - lo) * height;

                    // grid
                    ctx.strokeStyle = Qt.alpha(Kirigami.Theme.textColor, 0.08);
                    ctx.lineWidth = 1;
                    for (let g = 0; g <= 2; g++) {
                        const gy = Math.round(g * height / 2) + 0.5;
                        ctx.beginPath(); ctx.moveTo(0, gy); ctx.lineTo(width, gy); ctx.stroke();
                    }

                    spark.series.forEach((s, si) => {
                        const off = n - s.length;
                        ctx.strokeStyle = spark.colors[si] || Kirigami.Theme.textColor;
                        ctx.lineWidth = 2;
                        ctx.lineJoin = "round";
                        ctx.beginPath();
                        let pen = false;
                        s.forEach((v, i) => {
                            if (isNaN(v)) { pen = false; return; }
                            const px = x(i + off), py = y(v);
                            if (pen) ctx.lineTo(px, py); else ctx.moveTo(px, py);
                            pen = true;
                        });
                        ctx.stroke();
                    });
                }
            }

            Item {
                id: axis
                anchors.right: parent.right
                anchors.top: parent.top
                anchors.bottom: parent.bottom
                width: Math.max(hiLabel.implicitWidth, loLabel.implicitWidth)
                PC3.Label {
                    id: hiLabel
                    anchors.top: parent.top
                    anchors.right: parent.right
                    text: spark.range[1] + " " + spark.unit
                    font: Kirigami.Theme.smallFont; opacity: 0.6
                }
                PC3.Label {
                    id: loLabel
                    anchors.bottom: parent.bottom
                    anchors.right: parent.right
                    text: spark.range[0] + " " + spark.unit
                    font: Kirigami.Theme.smallFont; opacity: 0.6
                }
            }
        }
    }
}
