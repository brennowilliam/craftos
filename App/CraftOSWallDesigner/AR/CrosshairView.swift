import UIKit

/// Fixed crosshair in the middle of the screen with a live reading. Green means a steady reading.
final class CrosshairView: UIView {
    private let ring = CAShapeLayer()
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        ring.fillColor = nil
        ring.lineWidth = 2
        ring.shadowOpacity = 0.5
        ring.shadowRadius = 2
        ring.shadowOffset = .zero
        layer.addSublayer(ring)
        label.font = .monospacedDigitSystemFont(ofSize: 17, weight: .bold)
        label.textColor = .white
        label.textAlignment = .center
        label.backgroundColor = UIColor.black.withAlphaComponent(0.6)
        label.layer.cornerRadius = 14
        label.clipsToBounds = true
        addSubview(label)
        show("Move the phone slowly", good: false)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let c = CGPoint(x: bounds.midX, y: bounds.midY)
        let path = UIBezierPath(arcCenter: c, radius: 22, startAngle: 0, endAngle: 2 * .pi, clockwise: true)
        for (dx, dy) in [(1.0, 0.0), (-1, 0), (0, 1), (0, -1)] {
            path.move(to: CGPoint(x: c.x + 4 * dx, y: c.y + 4 * dy))
            path.addLine(to: CGPoint(x: c.x + 16 * dx, y: c.y + 16 * dy))
        }
        ring.path = path.cgPath
        let size = label.sizeThatFits(bounds.size)
        label.frame = CGRect(x: c.x - size.width / 2 - 12, y: c.y - 66, width: size.width + 24, height: size.height + 8)
    }

    func show(_ text: String, good: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.strokeColor = (good ? UIColor.systemGreen : .white).cgColor
        CATransaction.commit()
        guard label.text != text else { return }
        label.text = text
        setNeedsLayout()
    }
}
