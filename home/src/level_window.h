#pragma once
// Pegelanzeige des Benachrichtigungsdienstes (phoenix-notify): eine schmale Leiste oben in der Mitte wie bei der PS5,
// für Lautstärke (Lautstärketasten, phoenix-powerkey.py) und Helligkeit. Steht 1,6 s, kommt nicht in den Verlauf, liegt
// über allem (auch über Spielen), nimmt nie den Fokus und lässt Berührungen durch. Dreht sich wie die Toasts mit, wenn X
// hochkant steht (Lage aus /tmp/phoenix-game-rotate bzw. /tmp/phoenix-orientation).
//   dbus-send --session --dest=org.freedesktop.Notifications /org/freedesktop/Notifications \
//             org.phoenix.Notifications.ShowLevel string:volume int32:55
#include <QImage>
#include <QTimer>
#include <QWidget>

class LevelWindow : public QWidget {
	Q_OBJECT
public:
	explicit LevelWindow(QWidget *parent = nullptr);
	// kind: "volume", "mute" (Lautstärke stumm), "brightness"; percent 0..100
	void showLevel(const QString &kind, int percent);
protected:
	void paintEvent(QPaintEvent *) override;
private:
	QImage render(const QString &kind, int percent) const;
	QImage m_img;
	QTimer m_hide;
};
