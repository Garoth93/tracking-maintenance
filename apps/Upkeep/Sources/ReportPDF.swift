import UIKit
import UpkeepCore

/// Draws the "Libretto di manutenzione" (A4) from a `MaintenanceReport`.
/// Same visual language as the app: tonal colors of the object, expressive
/// shapes, heavy expanded headlines.
enum ReportPDF {
    static func render(_ report: MaintenanceReport, currency: String, includeAttachments: Bool) -> Data {
        let composer = PDFComposer(report: report, currency: currency)
        return composer.render(includeAttachments: includeAttachments)
    }

    /// Temporary file with a readable name, for preview and sharing.
    static func write(_ data: Data, name: String) throws -> URL {
        let clean = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Report-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent("Libretto \(clean).pdf")
        try data.write(to: url, options: .atomic)
        return url
    }
}

private extension UIColor {
    convenience init(_ rgb: RGBColor, alpha: CGFloat = 1) {
        self.init(red: rgb.red, green: rgb.green, blue: rgb.blue, alpha: alpha)
    }
}

private final class PDFComposer {
    let report: MaintenanceReport
    let currency: String
    let page = CGRect(x: 0, y: 0, width: 595, height: 842)
    let margin: CGFloat = 36
    var width: CGFloat { page.width - 2 * margin }
    var y: CGFloat = 0
    var pageNumber = 0
    var context: UIGraphicsPDFRendererContext!

    // Palette (always light: it is meant for printing).
    let accent: UIColor
    let container: UIColor
    let onContainer: UIColor
    let surfaceLow: UIColor
    let surfaceHigh: UIColor
    let text: UIColor
    let muted: UIColor
    let outline: UIColor
    let scheme: MaterialScheme

    init(report: MaintenanceReport, currency: String) {
        self.report = report
        self.currency = currency
        let tones = ItemTones(hex: report.color, dark: false)
        scheme = MaterialScheme(seed: report.color, dark: false)
        accent = UIColor(tones.accent)
        container = UIColor(tones.container)
        onContainer = UIColor(tones.onContainer)
        surfaceLow = UIColor(scheme.surfaceContainerLow)
        surfaceHigh = UIColor(scheme.surfaceContainerHighest)
        text = UIColor(scheme.onSurface)
        muted = UIColor(scheme.onSurfaceVariant)
        outline = UIColor(scheme.outlineVariant)
    }

    // MARK: Fonts and text

    func rounded(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        if let d = base.fontDescriptor.withDesign(.rounded) { return UIFont(descriptor: d, size: size) }
        return base
    }

    func expanded(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
        UIFont.systemFont(ofSize: size, weight: weight, width: .expanded)
    }

    func attributed(_ s: String, _ font: UIFont, _ color: UIColor, align: NSTextAlignment = .left, kern: CGFloat = 0) -> NSAttributedString {
        let p = NSMutableParagraphStyle()
        p.alignment = align
        p.lineBreakMode = .byWordWrapping
        return NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: p, .kern: kern])
    }

    func height(_ a: NSAttributedString, width: CGFloat) -> CGFloat {
        ceil(a.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude),
                            options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).height)
    }

    @discardableResult
    func draw(_ a: NSAttributedString, x: CGFloat, y: CGFloat, width: CGFloat) -> CGFloat {
        let h = height(a, width: width)
        a.draw(with: CGRect(x: x, y: y, width: width, height: h), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        return h
    }

    // MARK: Shapes

    func polar(_ kind: ExpressiveShape, in rect: CGRect, rotation: Double = 0) -> UIBezierPath {
        let path = UIBezierPath()
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let scale = min(rect.width, rect.height) / 2
        for i in 0...200 {
            let a = Double(i) / 200 * 2 * .pi
            let r = kind.radius(a - rotation - kind.baseRotation) * scale
            let p = CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        path.close()
        return path
    }

    func symbol(_ name: String, size: CGFloat, color: UIColor) -> UIImage? {
        let config = UIImage.SymbolConfiguration(pointSize: size, weight: .bold)
        return UIImage(systemName: name, withConfiguration: config)?.withTintColor(color, renderingMode: .alwaysOriginal)
            ?? UIImage(systemName: "shippingbox.fill", withConfiguration: config)?.withTintColor(color, renderingMode: .alwaysOriginal)
    }

    func statusColors(_ s: DueStatus) -> (fill: UIColor, text: UIColor) {
        switch s {
        case .ok: return (UIColor(scheme.successContainer), UIColor(scheme.onSuccessContainer))
        case .soon: return (UIColor(scheme.warningContainer), UIColor(scheme.onWarningContainer))
        case .overdue: return (UIColor(scheme.errorContainer), UIColor(scheme.onErrorContainer))
        }
    }

    // MARK: Pages

    func newPage() {
        context.beginPage()
        pageNumber += 1
        y = margin
        let footerY = page.height - margin + 6
        outline.setFill()
        UIBezierPath(rect: CGRect(x: margin, y: footerY - 8, width: width, height: 0.6)).fill()
        draw(attributed("Upkeep · Libretto di manutenzione · \(report.assetName)", rounded(8, .semibold), muted),
             x: margin, y: footerY, width: width - 60)
        draw(attributed("pag. \(pageNumber)", rounded(8, .bold), muted, align: .right), x: margin, y: footerY, width: width)
    }

    var bottom: CGFloat { page.height - margin - 14 }

    func ensure(_ h: CGFloat) {
        if y + h > bottom { newPage() }
    }

    func sectionTitle(_ title: String) {
        ensure(44)
        y += 14
        let shape = polar(.cookie9, in: CGRect(x: margin, y: y + 1, width: 16, height: 16))
        accent.setFill()
        shape.fill()
        draw(attributed(title.uppercased(), rounded(11, .heavy), text, kern: 1.2), x: margin + 24, y: y + 1, width: width - 24)
        y += 26
    }

    // MARK: Render

    func render(includeAttachments: Bool) -> Data {
        let renderer = UIGraphicsPDFRenderer(bounds: page, format: {
            let f = UIGraphicsPDFRendererFormat()
            f.documentInfo = [
                kCGPDFContextTitle as String: "Libretto di manutenzione – \(report.assetName)",
                kCGPDFContextCreator as String: "Upkeep"
            ]
            return f
        }())
        return renderer.pdfData { ctx in
            context = ctx
            newPage()
            header()
            tiles()
            details()
            deadlines()
            mounts()
            costsByYear()
            costsByType()
            history()
            attachmentList()
            if includeAttachments { attachmentPages() }
        }
    }

    func header() {
        let rect = CGRect(x: margin, y: y, width: width, height: 196)
        let card = UIBezierPath(roundedRect: rect, cornerRadius: 34)
        container.setFill()
        card.fill()
        UIGraphicsGetCurrentContext()?.saveGState()
        card.addClip()
        accent.withAlphaComponent(0.14).setFill()
        polar(.sunny, in: CGRect(x: rect.maxX - 150, y: rect.minY - 90, width: 260, height: 260), rotation: 0.3).fill()
        polar(.clover4, in: CGRect(x: rect.maxX - 70, y: rect.maxY - 60, width: 110, height: 110)).fill()
        UIGraphicsGetCurrentContext()?.restoreGState()

        let badge = CGRect(x: rect.minX + 22, y: rect.minY + 24, width: 82, height: 82)
        accent.setFill()
        polar(ExpressiveShape.cookie9, in: badge).fill()
        if let icon = symbol(report.icon, size: 32, color: .white) {
            let s = icon.size
            icon.draw(in: CGRect(x: badge.midX - s.width / 2, y: badge.midY - s.height / 2, width: s.width, height: s.height))
        }

        let textX = badge.maxX + 18
        let textW = rect.maxX - 22 - textX
        var ty = rect.minY + 26
        ty += draw(attributed("LIBRETTO DI MANUTENZIONE", rounded(9, .heavy), onContainer, kern: 1.6), x: textX, y: ty, width: textW) + 4
        ty += draw(attributed(report.assetName, expanded(26, .heavy), onContainer), x: textX, y: ty, width: textW) + 2
        let sub = ([report.typeName] + report.fields.prefix(2).map(\.value)).joined(separator: " · ")
        draw(attributed(sub, rounded(11, .semibold), onContainer), x: textX, y: ty, width: textW)

        let line = rect.minY + 128
        let period = report.year.map { "Anno \($0)" } ?? "Tutto lo storico"
        draw(attributed("\(period) · aggiornato al \(Fmt.date(report.generatedOn))", rounded(10, .semibold), onContainer),
             x: rect.minX + 22, y: line + 14, width: width - 44)
        if !report.unit.isEmpty {
            draw(attributed(Fmt.meter(report.currentMeter, unit: report.unit), expanded(22, .black), onContainer, align: .right),
                 x: rect.minX + 22, y: line + 8, width: width - 44)
        }
        y = rect.maxY + 14
    }

    func tiles() {
        var items: [(String, String)] = [
            (Fmt.moneyShort(report.totalCost, symbol: currency), "Spesa"),
            ("\(report.operationsCount)", report.operationsCount == 1 ? "Operazione" : "Operazioni")
        ]
        if !report.unit.isEmpty {
            items.append((Fmt.meter(report.distance, unit: report.unit), "Percorsi da \(Fmt.date(report.createdOn))"))
            items.append((report.costPerUnit.map { Fmt.number($0, decimals: 2, fixed: true) + " " + currency } ?? "–",
                          "Costo per \(report.unit)"))
        } else {
            items.append((Fmt.date(report.createdOn), "Aggiunto il"))
            items.append(("\(report.deadlines.count)", "Scadenze"))
        }
        let gap: CGFloat = 10
        let w = (width - gap * CGFloat(items.count - 1)) / CGFloat(items.count)
        for (i, item) in items.enumerated() {
            let r = CGRect(x: margin + CGFloat(i) * (w + gap), y: y, width: w, height: 70)
            (i == 0 ? accent : surfaceHigh).setFill()
            UIBezierPath(roundedRect: r, cornerRadius: i == 0 ? 26 : 18).fill()
            let fg: UIColor = i == 0 ? .white : text
            draw(attributed(item.0, rounded(17, .black), fg), x: r.minX + 12, y: r.minY + 14, width: w - 24)
            draw(attributed(item.1, rounded(8.5, .semibold), i == 0 ? .white : muted), x: r.minX + 12, y: r.minY + 44, width: w - 24)
        }
        y += 70
    }

    func details() {
        var pairs = report.fields.map { ($0.name, $0.value) }
        pairs.append(("Aggiunto il", Fmt.date(report.createdOn)))
        if !report.unit.isEmpty {
            pairs.append(("Valore iniziale", Fmt.meter(report.initialMeter, unit: report.unit)))
            pairs.append(("Valore attuale", Fmt.meter(report.currentMeter, unit: report.unit)))
        }
        sectionTitle("Dati")
        let colW = (width - 12) / 2
        var i = 0
        while i < pairs.count {
            ensure(36)
            for col in 0..<2 where i + col < pairs.count {
                let (k, v) = pairs[i + col]
                let x = margin + CGFloat(col) * (colW + 12)
                let r = CGRect(x: x, y: y, width: colW, height: 32)
                surfaceLow.setFill()
                UIBezierPath(roundedRect: r, cornerRadius: 12).fill()
                draw(attributed(k, rounded(9, .semibold), muted), x: x + 12, y: y + 10, width: colW * 0.42)
                draw(attributed(v, rounded(10, .bold), text, align: .right), x: x + colW * 0.42, y: y + 9, width: colW * 0.58 - 12)
            }
            y += 38
            i += 2
        }
        if !report.notes.isEmpty {
            let a = attributed(report.notes, UIFont.systemFont(ofSize: 10), muted)
            ensure(height(a, width: width) + 8)
            y += draw(a, x: margin, y: y, width: width) + 6
        }
    }

    func deadlines() {
        guard !report.deadlines.isEmpty else { return }
        sectionTitle("Scadenze")
        for d in report.deadlines {
            ensure(30)
            let colors = statusColors(d.status)
            let pill = CGRect(x: margin, y: y + 3, width: 66, height: 18)
            colors.fill.setFill()
            UIBezierPath(roundedRect: pill, cornerRadius: 9).fill()
            draw(attributed(d.status.label, rounded(8.5, .heavy), colors.text, align: .center), x: pill.minX, y: pill.minY + 3.5, width: pill.width)
            draw(attributed(d.title, rounded(11, .bold), text), x: margin + 78, y: y + 3, width: 220)
            draw(attributed(d.due, rounded(10, .semibold), muted, align: .right), x: margin + 300, y: y + 4, width: width - 300)
            y += 28
        }
    }

    func mounts() {
        guard !report.mounts.isEmpty else { return }
        sectionTitle(report.mountTitle)
        for m in report.mounts {
            ensure(26)
            let period = "dal \(Fmt.date(m.from))" + (m.to.map { " al \(Fmt.date($0))" } ?? " · montato ora")
            draw(attributed(m.name, rounded(11, .bold), text), x: margin, y: y, width: 170)
            draw(attributed(period, rounded(10, .medium), muted), x: margin + 175, y: y + 1, width: 230)
            draw(attributed(Fmt.meter(m.distance, unit: report.unit.isEmpty ? "km" : report.unit), rounded(10.5, .heavy), accent, align: .right),
                 x: margin, y: y + 1, width: width)
            y += 24
        }
    }

    func costsByYear() {
        let years = report.costByYear.filter { $0.total > 0 }
        guard years.count > 1 else { return }
        sectionTitle("Spese per anno")
        let chartH: CGFloat = 120
        ensure(chartH + 34)
        let maxV = years.map(\.total).max() ?? 1
        let slot = width / CGFloat(years.count)
        let barW = min(46, slot * 0.6)
        for (i, item) in years.enumerated() {
            let h = max(6, chartH * CGFloat(item.total / maxV))
            let x = margin + CGFloat(i) * slot + (slot - barW) / 2
            let r = CGRect(x: x, y: y + chartH - h + 14, width: barW, height: h)
            (item.year == report.generatedOn.year ? accent : container).setFill()
            UIBezierPath(roundedRect: r, byRoundingCorners: [.topLeft, .topRight], cornerRadii: CGSize(width: 12, height: 12)).fill()
            draw(attributed(Fmt.moneyShort(item.total, symbol: currency), rounded(8, .bold), text, align: .center),
                 x: x - 14, y: r.minY - 12, width: barW + 28)
            draw(attributed(String(item.year), rounded(9, .heavy), muted, align: .center), x: x - 10, y: y + chartH + 18, width: barW + 20)
        }
        y += chartH + 34
    }

    func costsByType() {
        let slices = report.costByType.filter { $0.total > 0 }
        guard !slices.isEmpty else { return }
        sectionTitle(report.year == nil ? "Spese per operazione" : "Spese per operazione (tutti gli anni)")
        let maxV = slices.first?.total ?? 1
        for s in slices.prefix(10) {
            ensure(24)
            draw(attributed(s.name, rounded(10, .bold), text), x: margin, y: y + 2, width: 150)
            let barX = margin + 160, barW = width - 160 - 90
            surfaceHigh.setFill()
            UIBezierPath(roundedRect: CGRect(x: barX, y: y + 5, width: barW, height: 9), cornerRadius: 4.5).fill()
            UIColor(ItemTones(hex: s.color, dark: false).accent).setFill()
            UIBezierPath(roundedRect: CGRect(x: barX, y: y + 5, width: max(9, barW * CGFloat(s.total / maxV)), height: 9), cornerRadius: 4.5).fill()
            draw(attributed(Fmt.money(s.total, symbol: currency), rounded(10, .heavy), text, align: .right), x: margin, y: y + 2, width: width)
            y += 22
        }
    }

    func history() {
        sectionTitle("Storico operazioni")
        if report.years.isEmpty {
            draw(attributed("Nessuna operazione registrata nel periodo.", UIFont.systemFont(ofSize: 10), muted), x: margin, y: y, width: width)
            y += 18
            return
        }
        let dateW: CGFloat = 70, meterW: CGFloat = 76, costW: CGFloat = 72
        let titleW = width - dateW - meterW - costW - 24
        for year in report.years {
            ensure(64)
            let band = CGRect(x: margin, y: y, width: width, height: 26)
            container.setFill()
            UIBezierPath(roundedRect: band, cornerRadius: 13).fill()
            draw(attributed(String(year.year), expanded(12, .black), onContainer), x: band.minX + 14, y: band.minY + 6, width: 100)
            draw(attributed(year.total > 0 ? Fmt.money(year.total, symbol: currency) : "", rounded(10.5, .heavy), onContainer, align: .right),
                 x: band.minX, y: band.minY + 6, width: band.width - 14)
            y += 32
            for (i, row) in year.rows.enumerated() {
                let title = attributed(row.title, rounded(10.5, .bold), text)
                let details: NSAttributedString? = row.details.isEmpty && row.attachments == 0 ? nil :
                    attributed(row.details + (row.attachments > 0 ? (row.details.isEmpty ? "" : " · ") + "\(row.attachments) allegat\(row.attachments == 1 ? "o" : "i")" : ""),
                               UIFont.systemFont(ofSize: 8.5), muted)
                let h = max(22, height(title, width: titleW) + (details.map { height($0, width: titleW) + 2 } ?? 0) + 10)
                ensure(h)
                if i % 2 == 0 {
                    surfaceLow.setFill()
                    UIBezierPath(roundedRect: CGRect(x: margin, y: y, width: width, height: h), cornerRadius: 10).fill()
                }
                let x0 = margin + 8
                draw(attributed(Fmt.date(row.date), rounded(9.5, .semibold), muted), x: x0, y: y + 5, width: dateW)
                var ty = y + 5
                ty += draw(title, x: x0 + dateW + 4, y: ty, width: titleW)
                if let details { draw(details, x: x0 + dateW + 4, y: ty + 2, width: titleW) }
                if let m = row.meter {
                    draw(attributed(Fmt.meter(m, unit: report.unit), rounded(9.5, .semibold), text, align: .right),
                         x: x0 + dateW + titleW + 8, y: y + 5, width: meterW)
                }
                if let c = row.cost {
                    draw(attributed(Fmt.money(c, symbol: currency), rounded(9.5, .heavy), text, align: .right),
                         x: margin + width - costW - 8, y: y + 5, width: costW)
                }
                y += h + 2
            }
            y += 6
        }
    }

    func attachmentList() {
        guard !report.attachments.isEmpty else { return }
        sectionTitle("Documenti e allegati")
        for a in report.attachments {
            ensure(22)
            draw(attributed(a.kind.label, rounded(8.5, .heavy), accent), x: margin, y: y + 1, width: 80)
            draw(attributed(a.name.isEmpty ? a.kind.label : a.name, rounded(10, .bold), text), x: margin + 84, y: y, width: width - 200)
            draw(attributed((a.isPDF ? "PDF" : "Immagine") + " · " + Fmt.date(a.addedOn), rounded(9, .medium), muted, align: .right),
                 x: margin, y: y + 1, width: width)
            y += 20
        }
    }

    /// One page per image, every page of attached PDFs, each with a caption band.
    func attachmentPages() {
        for a in report.attachments {
            let url = AttachmentFiles.url(for: a)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let caption = "\(a.kind.label) · \(a.name.isEmpty ? a.kind.label : a.name) · \(Fmt.date(a.addedOn))"
            if a.isPDF {
                guard let doc = CGPDFDocument(url as CFURL), doc.numberOfPages > 0 else { continue }
                for n in 1...doc.numberOfPages {
                    guard let pdfPage = doc.page(at: n) else { continue }
                    let area = startAttachmentPage(caption + (doc.numberOfPages > 1 ? " · \(n)/\(doc.numberOfPages)" : ""))
                    let box = pdfPage.getBoxRect(.mediaBox)
                    let target = fit(box.size, in: area)
                    guard let cg = UIGraphicsGetCurrentContext() else { continue }
                    cg.saveGState()
                    cg.translateBy(x: target.minX, y: target.maxY)
                    cg.scaleBy(x: target.width / box.width, y: -target.height / box.height)
                    cg.translateBy(x: -box.minX, y: -box.minY)
                    cg.drawPDFPage(pdfPage)
                    cg.restoreGState()
                }
            } else if let image = UIImage(contentsOfFile: url.path) {
                let area = startAttachmentPage(caption)
                let target = fit(image.size, in: area)
                let cg = UIGraphicsGetCurrentContext()
                cg?.saveGState()
                UIBezierPath(roundedRect: target, cornerRadius: 10).addClip()
                image.draw(in: target)
                cg?.restoreGState()
            }
        }
    }

    func startAttachmentPage(_ caption: String) -> CGRect {
        newPage()
        let band = CGRect(x: margin, y: y, width: width, height: 30)
        container.setFill()
        UIBezierPath(roundedRect: band, cornerRadius: 15).fill()
        draw(attributed(caption, rounded(10, .bold), onContainer), x: band.minX + 14, y: band.minY + 8, width: band.width - 28)
        return CGRect(x: margin, y: band.maxY + 12, width: width, height: bottom - band.maxY - 16)
    }

    func fit(_ size: CGSize, in area: CGRect) -> CGRect {
        guard size.width > 0, size.height > 0 else { return area }
        let scale = min(area.width / size.width, area.height / size.height)
        let w = size.width * scale, h = size.height * scale
        return CGRect(x: area.midX - w / 2, y: area.minY, width: w, height: h)
    }
}
