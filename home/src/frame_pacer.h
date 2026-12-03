// Bildrate des Dashboards im Leerlauf: Ohne Eingabe driftet nur noch der Hintergrund (Partikel, Lichtflecken) --
// dafür reichen 20 Bilder pro Sekunde, 60 lasten die Mali-G71 im Leerlauf voll aus. Eingaben (Tasten, Controller,
// Touch) und alles, was QML über "hold" meldet (Übergänge, Video, Spielstart), laufen sofort wieder mit 60.
// Umgesetzt über das Swap-Intervall (eglSwapInterval im Render-Thread): 60 Hz / 3 = 20 Bilder.
#pragma once
#include <QObject>
#include <QTimer>
#include <atomic>

class QQuickWindow;

class FramePacer : public QObject {
	Q_OBJECT
	Q_PROPERTY(int idleFps READ idleFps WRITE setIdleFps NOTIFY changed)   // 60, 30, 20 oder 15
	Q_PROPERTY(bool hold READ hold WRITE setHold NOTIFY changed)           // true: volle Bildrate, solange gesetzt
	Q_PROPERTY(bool idle READ idle NOTIFY changed)
public:
	explicit FramePacer(QObject *parent = nullptr);
	void attach(QQuickWindow *win);
	int idleFps() const { return m_idleFps; }
	void setIdleFps(int fps);
	bool hold() const { return m_hold; }
	void setHold(bool h);
	bool idle() const { return m_idle; }
	Q_INVOKABLE void poke();   // Aktivität melden (volle Bildrate für die nächsten Sekunden)
signals:
	void changed();
protected:
	bool eventFilter(QObject *o, QEvent *e) override;
private:
	void update();
	QQuickWindow *m_win = nullptr;
	QTimer m_calm;
	int m_idleFps = 20;
	bool m_hold = false, m_idle = false;
	std::atomic<int> m_want{1};
	int m_applied = 1;   // (nur im Render-Thread)
};
