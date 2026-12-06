import SwiftUI

struct NotchMetrics {
    var notch: CGSize          // physical notch (or the thin strip on notch-less displays)
    var hasNotch: Bool
    static let ear: CGFloat = 8 // concave top-corner radius

    var headerHeight: CGFloat { hasNotch ? notch.height : 34 }
    var closed: CGSize { CGSize(width: notch.width + 2 * Self.ear, height: notch.height) }
    var open: CGSize { CGSize(width: max(580, notch.width + 380), height: headerHeight + 8 + 132 + 16) }
    var peek: CGSize {
        hasNotch ? CGSize(width: notch.width + 2 * Self.ear + 36, height: notch.height + 30)
                 : CGSize(width: 260, height: 34)
    }
    func size(_ p: NotchPhase) -> CGSize {
        switch p { case .closed: return closed; case .peek: return peek; case .open: return open }
    }
}

/// The notch silhouette: flat against the screen edge, concave "ears" on top, round bottom corners.
struct NotchShape: Shape {
    var top: CGFloat
    var bottom: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(top, bottom) }
        set { top = newValue.first; bottom = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        let t = min(top, r.height / 2, r.width / 4)
        let b = min(bottom, r.height - t, r.width / 2 - t)
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + t, y: r.minY + t), control: CGPoint(x: r.minX + t, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + t, y: r.maxY - b))
        p.addQuadCurve(to: CGPoint(x: r.minX + t + b, y: r.maxY), control: CGPoint(x: r.minX + t, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - t - b, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.maxX - t, y: r.maxY - b), control: CGPoint(x: r.maxX - t, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - t, y: r.minY + t))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - t, y: r.minY))
        p.closeSubpath()
        return p
    }
}

struct NotchRootView: View {
    @ObservedObject var model: TrayModel
    let metrics: NotchMetrics

    var body: some View {
        let size = metrics.size(model.phase)
        let shape = NotchShape(top: NotchMetrics.ear, bottom: model.phase == .open ? 26 : (model.phase == .peek ? 14 : 9))
        ZStack(alignment: .top) {
            Color.black
            TrayContent(model: model, metrics: metrics)
                .frame(width: metrics.open.width - 2 * NotchMetrics.ear, height: metrics.open.height)
                .opacity(model.phase == .open ? 1 : 0)
                .scaleEffect(model.phase == .open ? 1 : 0.92, anchor: .top)
                .blur(radius: model.phase == .open ? 0 : 6)
            PeekContent(model: model)
                .frame(width: metrics.peek.width - 2 * NotchMetrics.ear, height: metrics.peek.height,
                       alignment: metrics.hasNotch ? .bottom : .center)
                .opacity(model.phase == .peek ? 1 : 0)
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .clipShape(shape)
        .shadow(color: .black.opacity(model.phase == .closed ? 0 : 0.4), radius: 14, y: 6)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.36, dampingFraction: 0.8), value: model.phase)
        .environment(\.colorScheme, .dark)
    }
}

/// Compact status under the notch when a batch finishes while the tray is closed.
struct PeekContent: View {
    @ObservedObject var model: TrayModel

    var body: some View {
        HStack(spacing: 6) {
            if model.isUploading {
                ProgressView().controlSize(.small).scaleEffect(0.6).frame(width: 14, height: 14)
                Text(L("Sending…", "보내는 중…"))
            } else if model.noticeIsError {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(L("Upload failed", "전송 실패"))
            } else {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                Text(L("Path copied", "경로 복사됨"))
            }
        }
        .font(.system(size: 12, weight: .medium))
        .foregroundStyle(.white)
        .frame(height: 30)
    }
}

struct TrayContent: View {
    @ObservedObject var model: TrayModel
    let metrics: NotchMetrics

    var body: some View {
        VStack(spacing: 8) {
            header
            HStack(spacing: 10) {
                dropZone.frame(width: 200)
                Group {
                    if model.host.isEmpty { hostPicker }
                    else if model.items.isEmpty { howTo }
                    else { recent }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
            .frame(height: 132)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 16)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    // Sits in the band beside the physical notch, so the tray wastes no height on it.
    private var header: some View {
        HStack(spacing: 6) {
            Menu {
                hostMenuItems
            } label: {
                Label(model.host.isEmpty ? L("Choose host", "호스트 선택") : model.host, systemImage: "server.rack")
                    .font(.system(size: 12, weight: .semibold))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(L("Where files are sent", "파일을 보낼 서버"))
            Spacer(minLength: metrics.hasNotch ? metrics.notch.width + 8 : 8)
            Text(model.remoteDir)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.head)
            Button { model.onSettings?() } label: {
                Image(systemName: "gearshape.fill").font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 22).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L("Settings", "설정"))
        }
        .frame(height: metrics.headerHeight)
    }

    @ViewBuilder private var hostMenuItems: some View {
        ForEach(model.hosts, id: \.self) { h in
            Button { model.select(host: h) } label: {
                if h == model.host { Label(h, systemImage: "checkmark") } else { Text(h) }
            }
        }
        if !model.hosts.isEmpty { Divider() }
        Button(L("Other…", "직접 입력…")) { model.onCustomHost?() }
    }

    private var dropZone: some View {
        let active = model.dragging
        return VStack(spacing: 7) {
            Image(systemName: active ? "arrow.down.circle.fill" : "tray.and.arrow.down.fill")
                .font(.system(size: 26, weight: .medium))
                .symbolRenderingMode(.hierarchical)
            Text(active ? L("Release to send", "놓으면 전송") : L("Drop files or press ⌘V", "끌어다 놓거나 ⌘V"))
                .font(.system(size: 12, weight: .semibold))
            if !active {
                if let c = model.clipboardSummary {
                    Button { model.pasteClipboard() } label: {
                        Label(c, systemImage: "doc.on.clipboard")
                            .font(.system(size: 11, weight: .medium)).lineLimit(1).truncationMode(.middle)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .background(Capsule().fill(Color.white.opacity(0.16)))
                    }
                    .buttonStyle(.plain)
                    .help(L("Send what's on the clipboard", "클립보드 내용 보내기"))
                } else if let n = model.notice {
                    Text(n).font(.system(size: 10.5))
                        .foregroundStyle(model.noticeIsError ? Color.orange : Color.green)
                        .multilineTextAlignment(.center).lineLimit(2)
                        .transition(.opacity)
                }
            }
        }
        .padding(.horizontal, 10)
        .foregroundStyle(active ? Color.accentColor : Color.white.opacity(0.9))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .fill(active ? Color.accentColor.opacity(0.18) : Color.white.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
            .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            .foregroundStyle(active ? Color.accentColor : Color.white.opacity(0.22)))
        .scaleEffect(active ? 1.03 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: active)
        .animation(.easeOut(duration: 0.15), value: model.notice)
    }

    private var howTo: some View {
        VStack(alignment: .leading, spacing: 9) {
            step("1", L("Drop a file here, or copy a screenshot and press ⌘V", "파일을 놓거나, 스크린샷을 복사한 뒤 ⌘V"))
            step("2", L("It lands in \(model.remoteDir) on \(model.host)", "\(model.host)의 \(model.remoteDir)에 올라가요"))
            step("3", L("The remote path is copied — paste it in your SSH session", "원격 경로가 복사돼요 — SSH 세션에 붙여넣기"))
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.04)))
    }

    private func step(_ n: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(n).font(.system(size: 10, weight: .bold, design: .rounded))
                .frame(width: 17, height: 17)
                .background(Circle().fill(Color.white.opacity(0.14)))
            Text(text).font(.system(size: 11.5)).foregroundStyle(Color.white.opacity(0.75))
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var hostPicker: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L("Where should files go?", "어디로 보낼까요?"))
                .font(.system(size: 12, weight: .semibold))
            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 4) {
                    ForEach(model.hosts, id: \.self) { h in
                        Button { model.select(host: h) } label: {
                            HStack {
                                Image(systemName: "server.rack").foregroundStyle(.secondary)
                                Text(h)
                                Spacer()
                            }
                            .font(.system(size: 12))
                            .padding(.horizontal, 10).frame(height: 26)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(0.08)))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    Button { model.onCustomHost?() } label: {
                        HStack {
                            Image(systemName: "plus")
                            Text(L("Other host…", "직접 입력…"))
                            Spacer()
                        }
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                        .padding(.horizontal, 10).frame(height: 26).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 2)
    }

    private var recent: some View {
        VStack(spacing: 6) {
            ForEach(model.items.prefix(3)) { item in
                RecentRow(item: item, copied: model.copiedID == item.id) { path in
                    model.copy(TrayModel.shellQuote(path), from: item.id)
                }
                .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity), removal: .opacity))
            }
            Spacer(minLength: 0)
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.85), value: model.items.map(\.id))
    }
}

struct RecentRow: View {
    let item: TossItem
    let copied: Bool
    let onCopy: (String) -> Void
    @State private var hover = false

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if let t = item.thumb {
                    Image(nsImage: t).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Color.white.opacity(0.08)
                }
            }
            .frame(width: 28, height: 28)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

            VStack(alignment: .leading, spacing: 1) {
                Text(item.name).font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1).truncationMode(.middle)
                Group {
                    switch item.state {
                    case .uploading: Text(L("Sending…", "보내는 중…"))
                    case .done(let path): Text(path).font(.system(size: 10, design: .monospaced))
                    case .failed(let msg): Text(msg).foregroundStyle(.orange)
                    }
                }
                .font(.system(size: 10)).foregroundStyle(.secondary)
                .lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 4)
            trailing
        }
        .padding(.horizontal, 8)
        .frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color.white.opacity(hover ? 0.12 : 0.06)))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { if case .done(let p) = item.state { onCopy(p) } }
        .help(helpText)
    }

    private var helpText: String {
        switch item.state {
        case .done: return L("Click to copy the path again", "클릭하면 경로 다시 복사")
        case .failed(let m): return m
        case .uploading: return ""
        }
    }

    @ViewBuilder private var trailing: some View {
        switch item.state {
        case .uploading:
            ProgressView().controlSize(.small).scaleEffect(0.7).frame(width: 16, height: 16)
        case .done:
            if copied {
                Text(L("Copied", "복사됨")).font(.system(size: 10, weight: .semibold)).foregroundStyle(.green)
            } else {
                Image(systemName: hover ? "doc.on.doc" : "checkmark.circle.fill")
                    .font(.system(size: 12)).foregroundStyle(hover ? Color.white.opacity(0.8) : Color.green)
            }
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 12)).foregroundStyle(.orange)
        }
    }
}
