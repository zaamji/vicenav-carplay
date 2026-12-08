import UIKit
import MapLibre

final class ViceRadarHUDView: UIView {
    private let speedBox = UIView()
    private let speedLabel = UILabel()
    private let unitLabel = UILabel()
    private let streetBanner = UILabel()
    private let frameOverlay = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        setupHUD()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupHUD() {
        frameOverlay.translatesAutoresizingMaskIntoConstraints = false
        frameOverlay.isUserInteractionEnabled = false
        frameOverlay.layer.borderColor = UIColor(hex: "#FF3D8B").withAlphaComponent(0.75).cgColor
        frameOverlay.layer.borderWidth = 2
        frameOverlay.layer.cornerRadius = 12
        addSubview(frameOverlay)

        speedBox.translatesAutoresizingMaskIntoConstraints = false
        speedBox.backgroundColor = UIColor(hex: "#0D0C16").withAlphaComponent(0.92)
        speedBox.layer.cornerRadius = 34
        speedBox.layer.borderWidth = 2.5
        speedBox.layer.borderColor = UIColor(hex: "#FF3D8B").cgColor
        addSubview(speedBox)

        speedLabel.translatesAutoresizingMaskIntoConstraints = false
        speedLabel.font = .monospacedDigitSystemFont(ofSize: 22, weight: .bold)
        speedLabel.textColor = .white
        speedLabel.text = "0"
        speedBox.addSubview(speedLabel)

        unitLabel.translatesAutoresizingMaskIntoConstraints = false
        unitLabel.font = .systemFont(ofSize: 9, weight: .bold)
        unitLabel.textColor = UIColor(hex: "#00F0FF")
        unitLabel.text = "km/h"
        speedBox.addSubview(unitLabel)

        streetBanner.translatesAutoresizingMaskIntoConstraints = false
        streetBanner.backgroundColor = UIColor(hex: "#0D0C16").withAlphaComponent(0.88)
        streetBanner.textColor = .white
        streetBanner.font = .systemFont(ofSize: 14, weight: .semibold)
        streetBanner.textAlignment = .center
        streetBanner.layer.cornerRadius = 6
        streetBanner.layer.masksToBounds = true
        streetBanner.isHidden = false
        streetBanner.text = "  Vice GPS Ready  "
        addSubview(streetBanner)

        NSLayoutConstraint.activate([
            frameOverlay.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: 6),
            frameOverlay.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -6),
            frameOverlay.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 6),
            frameOverlay.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -6),

            speedBox.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -16),
            speedBox.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: 14),
            speedBox.widthAnchor.constraint(equalToConstant: 68),
            speedBox.heightAnchor.constraint(equalToConstant: 68),

            speedLabel.centerYAnchor.constraint(equalTo: speedBox.centerYAnchor, constant: -6),
            speedLabel.centerXAnchor.constraint(equalTo: speedBox.centerXAnchor),

            unitLabel.topAnchor.constraint(equalTo: speedLabel.bottomAnchor, constant: 0),
            unitLabel.centerXAnchor.constraint(equalTo: speedBox.centerXAnchor),

            streetBanner.centerXAnchor.constraint(equalTo: centerXAnchor),
            streetBanner.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -16),
            streetBanner.heightAnchor.constraint(equalToConstant: 32),
            streetBanner.widthAnchor.constraint(greaterThanOrEqualToConstant: 180)
        ])
    }

    func update(speed: Int, unit: String, streetName: String) {
        speedLabel.text = "\(speed)"
        unitLabel.text = unit == "KM/H" ? "km/h" : "mph"
        streetBanner.text = "  \(streetName)  "
    }
}

enum VicePlayerArrowRenderer {
    static func image(arrowColor: UIColor, accentColor: UIColor) -> UIImage {
        let size = CGSize(width: 32, height: 32)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            let path = UIBezierPath()
            path.move(to: CGPoint(x: 16, y: 2))
            path.addLine(to: CGPoint(x: 28, y: 28))
            path.addLine(to: CGPoint(x: 16, y: 22))
            path.addLine(to: CGPoint(x: 4, y: 28))
            path.close()
            arrowColor.setFill()
            path.fill()
            accentColor.setStroke()
            path.lineWidth = 2.2
            path.stroke()
        }
    }

    static func destinationImage(accentColor: UIColor, routeColor: UIColor) -> UIImage {
        let size = CGSize(width: 34, height: 34)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            let house = UIBezierPath()
            house.move(to: CGPoint(x: 17, y: 3))
            house.addLine(to: CGPoint(x: 29, y: 12.5))
            house.addLine(to: CGPoint(x: 29, y: 27.5))
            house.addLine(to: CGPoint(x: 20.5, y: 27.5))
            house.addLine(to: CGPoint(x: 20.5, y: 19.5))
            house.addLine(to: CGPoint(x: 13.5, y: 19.5))
            house.addLine(to: CGPoint(x: 13.5, y: 27.5))
            house.addLine(to: CGPoint(x: 5, y: 27.5))
            house.addLine(to: CGPoint(x: 5, y: 12.5))
            house.close()
            accentColor.setFill()
            house.fill()
            UIColor.white.setStroke()
            house.lineWidth = 2.0
            house.stroke()

            let dot = UIBezierPath(ovalIn: CGRect(x: 14.2, y: 10.7, width: 5.6, height: 5.6))
            routeColor.setFill()
            dot.fill()
        }
    }
}

final class VicePlayerPuckView: MLNUserLocationAnnotationView {
    private let arrowLayer = CAShapeLayer()

    init(reuseIdentifier: String, arrowColor: UIColor, accentColor: UIColor) {
        super.init(reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 32, height: 32)

        let path = UIBezierPath()
        path.move(to: CGPoint(x: 16, y: 2))
        path.addLine(to: CGPoint(x: 28, y: 28))
        path.addLine(to: CGPoint(x: 16, y: 22))
        path.addLine(to: CGPoint(x: 4, y: 28))
        path.close()

        arrowLayer.path = path.cgPath
        arrowLayer.fillColor = arrowColor.cgColor
        arrowLayer.strokeColor = accentColor.cgColor
        arrowLayer.lineWidth = 2.2
        layer.addSublayer(arrowLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func update() {
        if let heading = userLocation?.heading?.trueHeading, heading >= 0 {
            let radians = CGFloat(heading * .pi / 180.0)
            transform = CGAffineTransform(rotationAngle: radians)
        }
    }
}

final class ViceDestinationAnnotationView: MLNAnnotationView {
    init(reuseIdentifier: String, accentColor: UIColor, routeColor: UIColor) {
        super.init(reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 34, height: 34)
        centerOffset = CGVector(dx: 0, dy: -12)

        let house = UIBezierPath()
        house.move(to: CGPoint(x: 17, y: 3))
        house.addLine(to: CGPoint(x: 29, y: 12.5))
        house.addLine(to: CGPoint(x: 29, y: 27.5))
        house.addLine(to: CGPoint(x: 20.5, y: 27.5))
        house.addLine(to: CGPoint(x: 20.5, y: 19.5))
        house.addLine(to: CGPoint(x: 13.5, y: 19.5))
        house.addLine(to: CGPoint(x: 13.5, y: 27.5))
        house.addLine(to: CGPoint(x: 5, y: 27.5))
        house.addLine(to: CGPoint(x: 5, y: 12.5))
        house.close()

        let houseLayer = CAShapeLayer()
        houseLayer.path = house.cgPath
        houseLayer.fillColor = accentColor.cgColor
        houseLayer.strokeColor = UIColor.white.cgColor
        houseLayer.lineWidth = 2.0
        layer.addSublayer(houseLayer)

        let dotLayer = CAShapeLayer()
        dotLayer.path = UIBezierPath(ovalIn: CGRect(x: 14.2, y: 10.7, width: 5.6, height: 5.6)).cgPath
        dotLayer.fillColor = routeColor.cgColor
        layer.addSublayer(dotLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

extension UIColor {
    convenience init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = CGFloat((int >> 16) & 0xFF) / 255.0
        let g = CGFloat((int >> 8) & 0xFF) / 255.0
        let b = CGFloat(int & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b, alpha: 1.0)
    }
}
