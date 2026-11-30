#pragma once
// Toast-Fenster des Benachrichtigungsdienstes (phoenix-notify): eine Karte oben rechts im Stil der PS5 (dunkel, abgerundet,
// Symbol links, App-Name, Titel, Text), die von rechts hereingleitet, ein paar Sekunden steht und wieder hinausgleitet.
// Es liegt über allem (auch über Spielen im Vollbild), nimmt nie den Fokus und lässt Berührungen durch.
// Ohne Compositor gibt es keine Transparenz: die Karte ist deckend, die runden Ecken kommen über eine Maske (XShape).
//
// Drehung: Im Dashboard ist X quer gedreht, die Karte steht normal. Während eines Spiels bleibt X im Hochformat und das
// Spiel dreht sein Bild selbst (home/session.sh, RECOMP_WINDOW_ROTATE); session.sh schreibt die Drehung dann nach
// /tmp/phoenix-game-rotate ("left"/"right"), und die Karte wird passend gedreht an die Ecke gesetzt, die für den
// Spieler oben rechts ist.
#include <QImage>
#include <QVariantAnimation>
#include <QWidget>

class ToastWindow : public QWidget {
	Q_OBJECT
public:
	explicit ToastWindow(QWidget *parent = nullptr);
	// eine Karte zeigen; "done" kommt, wenn sie wieder verschwunden ist
	void present(const QString &app, const QString &title, const QString &body, const QImage &icon, int ms);
	bool busy() const { return m_busy; }
signals:
	void done();
protected:
	void paintEvent(QPaintEvent *) override;
private:
	QImage render(const QString &app, const QString &title, const QString &body, const QImage &icon) const;
	void place(double t);          // t = 0 (draußen rechts) .. 1 (an seinem Platz)
	QImage m_card;                 // fertig gezeichnete (ggf. gedrehte) Karte
	int m_rot = 0;                 // 0, -90 (left), 90 (right)
	QSize m_logical;               // Spielerseite: Breite x Höhe des Bildschirms, wie der Spieler ihn sieht
	QVariantAnimation m_anim;
	bool m_busy = false, m_out = false;
	int m_hold = 5000;
};
