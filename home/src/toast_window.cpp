#include "toast_window.h"
#include <QBitmap>
#include <QFile>
#include <QGuiApplication>
#include <QPainter>
#include <QPainterPath>
#include <QScreen>
#include <QTimer>

// Maße der Karte (Pixel bei 1920x1200, wie das Dashboard)
static const int CW = 620, CH = 140, MARGIN = 36, RADIUS = 18;

ToastWindow::ToastWindow(QWidget *parent) : QWidget(parent) {
	setWindowFlags(Qt::Tool | Qt::FramelessWindowHint | Qt::WindowStaysOnTopHint | Qt::X11BypassWindowManagerHint |
	               Qt::WindowDoesNotAcceptFocus | Qt::WindowTransparentForInput);
	setAttribute(Qt::WA_ShowWithoutActivating);
	setAttribute(Qt::WA_TransparentForMouseEvents);
	setAttribute(Qt::WA_OpaquePaintEvent);
	m_anim.setDuration(380);
	connect(&m_anim, &QVariantAnimation::valueChanged, this, [this](const QVariant &v) { place(v.toDouble()); });
	connect(&m_anim, &QVariantAnimation::finished, this, [this] {
		if (!m_out) {   // drin: stehen lassen, dann hinaus
			QTimer::singleShot(m_hold, this, [this] {
				m_out = true;
				m_anim.setStartValue(1.0); m_anim.setEndValue(0.0);
				m_anim.setEasingCurve(QEasingCurve::InCubic);
				m_anim.start();
			});
		} else {
			hide();
			m_busy = false;
			emit done();
		}
	});
}

QImage ToastWindow::render(const QString &app, const QString &title, const QString &body, const QImage &icon) const {
	QImage img(CW, CH, QImage::Format_RGB32);
	img.fill(QColor("#070201"));   // (außerhalb der runden Ecken: von der Maske ohnehin ausgeschnitten)
	QPainter p(&img);
	p.setRenderHint(QPainter::Antialiasing);
	p.setRenderHint(QPainter::TextAntialiasing);
	QPainterPath card; card.addRoundedRect(QRectF(0.5, 0.5, CW - 1, CH - 1), RADIUS, RADIUS);
	QLinearGradient bg(0, 0, 0, CH);
	bg.setColorAt(0, QColor("#2c221c"));
	bg.setColorAt(1, QColor("#1a1412"));
	p.fillPath(card, bg);
	p.setPen(QPen(QColor(255, 255, 255, 40), 1));
	p.drawPath(card);

	// Symbol: das mitgeschickte Bild, sonst ein Kreis mit dem Anfangsbuchstaben der App
	const QRectF ir(22, (CH - 84) / 2.0, 84, 84);
	QPainterPath ip; ip.addRoundedRect(ir, 14, 14);
	if (!icon.isNull()) {
		p.save(); p.setClipPath(ip);
		p.drawImage(ir, icon.scaled(168, 168, Qt::KeepAspectRatioByExpanding, Qt::SmoothTransformation));
		p.restore();
	} else {
		QLinearGradient g(ir.topLeft(), ir.bottomRight());
		g.setColorAt(0, QColor("#ff7a18")); g.setColorAt(1, QColor("#e23b2f"));
		p.fillPath(ip, g);
		p.setPen(Qt::white);
		QFont f("Noto Sans"); f.setPixelSize(40); f.setWeight(QFont::Medium); p.setFont(f);
		p.drawText(ir, Qt::AlignCenter, (app.isEmpty() ? title : app).left(1).toUpper());
	}

	const int tx = 128, tw = CW - tx - 26;
	QFont small("Noto Sans"); small.setPixelSize(19);
	QFont bold("Noto Sans"); bold.setPixelSize(26); bold.setWeight(QFont::Medium);
	QFont text("Noto Sans"); text.setPixelSize(22);
	// oben: App-Name · jetzt
	p.setFont(small); p.setPen(QColor(255, 255, 255, 150));
	p.drawText(QRect(tx, 18, tw, 24), Qt::AlignLeft | Qt::AlignVCenter,
	           QFontMetrics(small).elidedText((app.isEmpty() ? QStringLiteral("Phoenix System") : app) + QStringLiteral("  ·  jetzt"), Qt::ElideRight, tw));
	// Titel
	p.setFont(bold); p.setPen(QColor("#ffffff"));
	p.drawText(QRect(tx, 44, tw, 34), Qt::AlignLeft | Qt::AlignVCenter, QFontMetrics(bold).elidedText(title, Qt::ElideRight, tw));
	// Text: bis zu zwei Zeilen
	p.setFont(text); p.setPen(QColor(255, 255, 255, 205));
	QString b = body.simplified();
	const QFontMetrics fm(text);
	QString line1 = b, line2;
	if (fm.horizontalAdvance(b) > tw) {   // an einer Wortgrenze umbrechen
		int cut = b.size();
		while (cut > 0 && fm.horizontalAdvance(b.left(cut)) > tw) cut = b.lastIndexOf(' ', cut - 1) > 0 ? b.lastIndexOf(' ', cut - 1) : cut - 1;
		line1 = b.left(cut); line2 = fm.elidedText(b.mid(cut).trimmed(), Qt::ElideRight, tw);
	}
	p.drawText(QRect(tx, 80, tw, 28), Qt::AlignLeft | Qt::AlignVCenter, line1);
	if (!line2.isEmpty()) p.drawText(QRect(tx, 106, tw, 28), Qt::AlignLeft | Qt::AlignVCenter, line2);
	p.end();
	return img;
}

void ToastWindow::present(const QString &app, const QString &title, const QString &body, const QImage &icon, int ms) {
	m_busy = true; m_out = false;
	m_hold = ms > 0 ? qBound(2500, ms, 12000) : 5000;
	// Lage des Bildschirms: quer -> normal; hochkant (Phoenix: immer, Dashboard und Spiele drehen selbst) -> Karte mitdrehen
	const QRect sg = QGuiApplication::primaryScreen() ? QGuiApplication::primaryScreen()->geometry() : QRect(0, 0, 1920, 1200);
	m_rot = 0;
	if (sg.width() < sg.height()) {   // X hochkant: wie das Spiel dreht, sonst die Lage des Tablets (auto-rotate.sh --self), sonst rechts
		QByteArray r;
		for (const char *path : { "/tmp/phoenix-game-rotate", "/tmp/phoenix-orientation" }) {
			QFile f(path);
			if (f.open(QIODevice::ReadOnly)) { r = f.readAll().trimmed(); if (r == "left" || r == "right") break; }
		}
		m_rot = r == "left" ? -90 : 90;
	}
	m_logical = m_rot ? QSize(sg.height(), sg.width()) : sg.size();
	QImage card = render(app, title, body, icon);
	QPainterPath shape; shape.addRoundedRect(QRectF(0, 0, CW, CH), RADIUS, RADIUS);
	QImage mask(CW, CH, QImage::Format_ARGB32_Premultiplied);
	mask.fill(Qt::transparent);
	{ QPainter mp(&mask); mp.setRenderHint(QPainter::Antialiasing); mp.fillPath(shape, Qt::black); }
	if (m_rot) {
		const QTransform t = QTransform().rotate(m_rot);
		card = card.transformed(t);
		mask = mask.transformed(t);
	}
	m_card = card;
	setFixedSize(m_card.size());
	// Maske (runde Ecken): Pixel mit mehr als halber Deckung gehören dazu
	setMask(QBitmap::fromImage(mask.createAlphaMask(Qt::ThresholdDither)));
	place(0.0);
	show();
	raise();
	m_anim.stop();
	m_anim.setStartValue(0.0); m_anim.setEndValue(1.0);
	m_anim.setEasingCurve(QEasingCurve::OutCubic);
	m_anim.start();
}

void ToastWindow::place(double t) {
	// Lage auf der Spielerseite: oben rechts, von rechts hereingleitend
	const int lw = m_logical.width(), lh = m_logical.height();
	const int lx = int(lw - (CW + MARGIN) * t + 0.5) + (t < 1e-6 ? 8 : 0), ly = MARGIN;
	Q_UNUSED(lh);
	int px = lx, py = ly;
	if (m_rot == -90) { px = ly; py = lw - (lx + CW); }           // X um 90° links: Spieler-x läuft nach oben
	else if (m_rot == 90) { px = m_logical.height() - ly - CH; py = lx; }   // rechts: Spieler-x läuft nach unten
	move(px, py);
}

void ToastWindow::paintEvent(QPaintEvent *) {
	QPainter p(this);
	p.drawImage(0, 0, m_card);
}
