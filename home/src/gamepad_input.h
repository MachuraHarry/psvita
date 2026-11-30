// Gamepads fürs Dashboard: Qt 6 hat keine Gamepad-Unterstützung, also direkt die Linux-Eingabegeräte (/dev/input/event*)
// lesen und in Tasten übersetzen: Pfeile, Enter (✕/Start), Escape (○), Menu (△), Space (□), PageUp/PageDown (L/R,
// auch als Trigger), Home (Guide/Select: Schnellmenü). Jeder Controller, den
// der Kernel als Gamepad meldet: das Handy-Gamepad (vita-pad, uinput), ein Bluetooth- oder USB-Controller.
#pragma once
#include <QObject>
#include <QHash>
#include <QTimer>

class QSocketNotifier;

class GamepadInput : public QObject {
	Q_OBJECT
public:
	explicit GamepadInput(QObject *parent = nullptr);
	~GamepadInput() override;

private:
	struct Dev { int fd; QSocketNotifier *n; };
	void scan();                       // neue Geräte öffnen (beim Start und alle 2 s: angesteckte Controller)
	void read_dev(const QString &path);
	void key(int qtKey, bool down);    // ein Tastendruck an das Fenster mit dem Fokus
	void dir(int axis, int v);         // Richtung (0 waagrecht, 1 senkrecht): -1, 0, 1 -- mit Wiederholung beim Halten
	QHash<QString, Dev> devs;
	QTimer rescan, repeat;
	int held[2] = {0, 0};              // gehaltene Richtung je Achse
	int stick[2] = {0, 0}, hat[2] = {0, 0};
	bool trig[2] = {false, false};     // LT/RT über die halbe Auslenkung (Flanke löst einmal aus)
	int repeatKey = 0;
};
