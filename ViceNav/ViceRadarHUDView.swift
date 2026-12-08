import UIKit
import MapLibre

final class ViceRadarHUDView: UIView {
    private let speedBox = UIView()
    private let speedLabel = UILabel()
    private let unitLabel = UILabel()
    private let streetBanner = UILabel()
    private let frameOverlay = UIView()

    // Bottom-left frosted CarPlay ETA bar (IMG_3108 style)
    private let etaCard = UIView()
    private let arrivalValueLabel = UILabel()
    private let arrivalCaptionLabel = UILabel()
    private let minutesValueLabel = UILabel()
    private let minutesCaptionLabel = UILabel()
    private let distanceValueLabel = UILabel()
    private let distanceCaptionLabel = UILabel()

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
        frameOverlay.layer.borderWidth = 0
        frameOverlay.layer.cornerRadius = 12
        addSubview(frameOverlay)

        speedBox.translatesAutoresizingMaskIntoConstraints = false
        speedBox.backgroundColor = UIColor(hex: "#0D0C16").withAlphaComponent(0.88)
        speedBox.layer.cornerRadius = 30
        speedBox.layer.borderWidth = 1
        speedBox.layer.borderColor = UIColor.white.withAlphaComponent(0.16).cgColor
        addSubview(speedBox)

        speedLabel.translatesAutoresizingMaskIntoConstraints = false
        speedLabel.font = .monospacedDigitSystemFont(ofSize: 20, weight: .bold)
        speedLabel.textColor = .white
        speedLabel.text = "0"
        speedBox.addSubview(speedLabel)

        unitLabel.translatesAutoresizingMaskIntoConstraints = false
        unitLabel.font = .systemFont(ofSize: 9, weight: .bold)
        unitLabel.textColor = UIColor.white.withAlphaComponent(0.75)
        unitLabel.text = "km/h"
        speedBox.addSubview(unitLabel)

        streetBanner.translatesAutoresizingMaskIntoConstraints = false
        streetBanner.backgroundColor = UIColor(hex: "#0D0C16").withAlphaComponent(0.88)
        streetBanner.textColor = .white
        streetBanner.font = .systemFont(ofSize: 13, weight: .semibold)
        streetBanner.textAlignment = .center
        streetBanner.layer.cornerRadius = 15
        streetBanner.layer.borderWidth = 1
        streetBanner.layer.borderColor = UIColor.white.withAlphaComponent(0.14).cgColor
        streetBanner.layer.masksToBounds = true
        streetBanner.isHidden = false
        streetBanner.text = "  GPS Ready  "
        addSubview(streetBanner)

        // Bottom-left Frosted ETA Pill
        etaCard.translatesAutoresizingMaskIntoConstraints = false
        etaCard.backgroundColor = UIColor(hex: "#0D0C16").withAlphaComponent(0.88)
        etaCard.layer.cornerRadius = 14
        etaCard.layer.borderWidth = 1
        etaCard.layer.borderColor = UIColor.white.withAlphaComponent(0.14).cgColor
        etaCard.isHidden = true
        addSubview(etaCard)

        let stack = UIStackView(arrangedSubviews: [
            makeMetricColumn(valueLabel: arrivalValueLabel, captionLabel: arrivalCaptionLabel, caption: "arrival"),
            makeMetricColumn(valueLabel: minutesValueLabel, captionLabel: minutesCaptionLabel, caption: "min"),
            makeMetricColumn(valueLabel: distanceValueLabel, captionLabel: distanceCaptionLabel, caption: "km")
        ])
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.axis = .horizontal
        stack.spacing = 14
        stack.alignment = .center
        etaCard.addSubview(stack)

        NSLayoutConstraint.activate([
            frameOverlay.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: 6),
            frameOverlay.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -6),
            frameOverlay.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 6),
            frameOverlay.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -6),

            speedBox.trailingAnchor.constraint(equalTo: safeAreaLayoutGuide.trailingAnchor, constant: -14),
            speedBox.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: 12),
            speedBox.widthAnchor.constraint(equalToConstant: 60),
            speedBox.heightAnchor.constraint(equalToConstant: 60),

            speedLabel.centerYAnchor.constraint(equalTo: speedBox.centerYAnchor, constant: -5),
            speedLabel.centerXAnchor.constraint(equalTo: speedBox.centerXAnchor),

            unitLabel.topAnchor.constraint(equalTo: speedLabel.bottomAnchor, constant: 0),
            unitLabel.centerXAnchor.constraint(equalTo: speedBox.centerXAnchor),

            etaCard.leadingAnchor.constraint(equalTo: safeAreaLayoutGuide.leadingAnchor, constant: 12),
            etaCard.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -12),

            stack.topAnchor.constraint(equalTo: etaCard.topAnchor, constant: 7),
            stack.bottomAnchor.constraint(equalTo: etaCard.bottomAnchor, constant: -7),
            stack.leadingAnchor.constraint(equalTo: etaCard.leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: etaCard.trailingAnchor, constant: -12),

            streetBanner.centerXAnchor.constraint(equalTo: centerXAnchor),
            streetBanner.bottomAnchor.constraint(equalTo: safeAreaLayoutGuide.bottomAnchor, constant: -14),
            streetBanner.heightAnchor.constraint(equalToConstant: 30),
            streetBanner.widthAnchor.constraint(greaterThanOrEqualToConstant: 150)
        ])
    }

    private func makeMetricColumn(valueLabel: UILabel, captionLabel: UILabel, caption: String) -> UIStackView {
        valueLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: .bold)
        valueLabel.textColor = .white
        valueLabel.textAlignment = .center

        captionLabel.font = .systemFont(ofSize: 10, weight: .medium)
        captionLabel.textColor = UIColor.white.withAlphaComponent(0.65)
        captionLabel.textAlignment = .center
        captionLabel.text = caption

        let col = UIStackView(arrangedSubviews: [valueLabel, captionLabel])
        col.axis = .vertical
        col.spacing = 0
        col.alignment = .center
        return col
    }

    func update(speed: Int, unit: String, streetName: String, remainingSeconds: Double?, remainingMeters: Double?) {
        speedLabel.text = "\(speed)"
        unitLabel.text = unit == "KM/H" ? "km/h" : "mph"
        streetBanner.text = "  \(streetName)  "

        if let sec = remainingSeconds, let meters = remainingMeters, sec > 0, meters > 0 {
            let formatter = DateFormatter()
            formatter.dateFormat = "HH:mm"
            arrivalValueLabel.text = formatter.string(from: Date().addingTimeInterval(sec))
            minutesValueLabel.text = "\(max(1, Int(round(sec / 60.0))))"
            distanceValueLabel.text = String(format: "%.1f", meters / 1000.0).replacingOccurrences(of: ".", with: ",")
            etaCard.isHidden = false
        } else {
            etaCard.isHidden = true
        }
    }
}

enum VicePlayerArrowRenderer {
    static func image(arrowColor: UIColor, accentColor: UIColor) -> UIImage {
        let size = CGSize(width: 34, height: 34)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            let disc = UIBezierPath(ovalIn: CGRect(x: 2.5, y: 2.5, width: 29, height: 29))
            UIColor(red: 0.04, green: 0.05, blue: 0.07, alpha: 1.0).setFill()
            disc.fill()
            UIColor.white.setStroke()
            disc.lineWidth = 2.5
            disc.stroke()

            let path = UIBezierPath()
            path.move(to: CGPoint(x: 17, y: 8.5))
            path.addLine(to: CGPoint(x: 23.5, y: 23.5))
            path.addLine(to: CGPoint(x: 17, y: 20.2))
            path.addLine(to: CGPoint(x: 10.5, y: 23.5))
            path.close()
            arrowColor.setFill()
            path.fill()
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
    private let discLayer = CAShapeLayer()
    private let arrowLayer = CAShapeLayer()

    init(reuseIdentifier: String, arrowColor: UIColor, accentColor: UIColor) {
        super.init(reuseIdentifier: reuseIdentifier)
        frame = CGRect(x: 0, y: 0, width: 34, height: 34)

        discLayer.path = UIBezierPath(ovalIn: CGRect(x: 2.5, y: 2.5, width: 29, height: 29)).cgPath
        discLayer.fillColor = UIColor(red: 0.04, green: 0.05, blue: 0.07, alpha: 1.0).cgColor
        discLayer.strokeColor = UIColor.white.cgColor
        discLayer.lineWidth = 2.5
        layer.addSublayer(discLayer)

        let path = UIBezierPath()
        path.move(to: CGPoint(x: 17, y: 8.5))
        path.addLine(to: CGPoint(x: 23.5, y: 23.5))
        path.addLine(to: CGPoint(x: 17, y: 20.2))
        path.addLine(to: CGPoint(x: 10.5, y: 23.5))
        path.close()

        arrowLayer.path = path.cgPath
        arrowLayer.fillColor = arrowColor.cgColor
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
