import AVFoundation
import CoreTransferable
import ImageIO
import Observation
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import UIKit
#else
import AppKit
#endif

/// A screenshot waiting to go with a message: the JPEG that will be sent, and its picture for the tray.
public struct ComposerImage: Identifiable {
    public let id = UUID()
    /// What is sent: a JPEG at most `ComposerImageEncoder.maxPixels` on its long side.
    public let jpeg: Data
    let preview: CGImage
    /// Set when this is a video kept as a video (`ComposerAttachments.keepsVideos`): `jpeg` is then its poster frame.
    public internal(set) var video: ChatVideoClip?
}

/// The screenshots on one message box, before they are sent (`SessionComposer`'s `attachments`). Each is made small enough
/// for an agent to read as it is added, so what the tray shows is what goes.
@MainActor
@Observable
public final class ComposerAttachments {
    public static let limit = 4

    public private(set) var images: [ComposerImage] = []
    /// Why the last image could not be added.
    public private(set) var problem: String?
    /// Keep a video as one video (its file, a poster frame and its length) for a host that sends videos. Off: a video
    /// is added as stills from across it, as before. A kept video's file is a copy the tray owns (`ComposerVideo.keep`):
    /// the picker's own is gone, or closed to the app, as soon as it is added. Taking it off the tray removes the copy;
    /// whoever takes the tray's contents (`take()`) removes it once it is sent (`ComposerAttachments.discard`).
    public var keepsVideos = false
    /// The most videos kept on one message, for a host that takes fewer videos than attachments.
    public var videoLimit = ComposerAttachments.limit

    public init() {}

    public var isEmpty: Bool { images.isEmpty }

    /// An empty tray may still own a picker load or an encoder. A host moving a draft must keep
    /// that tray alive until the last import finishes, including overlapping pastes.
    public var isImporting: Bool { imports > 0 }
    /// A failed import or removing the last attachment can end an image-only draft.
    @ObservationIgnored public var onEmpty: (@MainActor () -> Void)?
    private var imports = 0

    private func finishImport() {
        imports -= 1
        if !isImporting && isEmpty { onEmpty?() }
    }

    /// Reserve the tray before starting asynchronous work, including loading a selection from a provider.
    @discardableResult
    public func importAttachments(_ operation: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        imports += 1
        return Task {
            defer { finishImport() }
            await operation()
        }
    }

    var isFull: Bool { images.count >= Self.limit }

    /// Adds an image from the photo library, a file or the clipboard, made into a JPEG for sending.
    public func add(_ data: Data) async {
        imports += 1
        defer { finishImport() }
        guard !isFull else {
            problem = "At most \(Self.limit) screenshots on one message."
            return
        }
        guard let encoded = await Task.detached(priority: .userInitiated, operation: {
            ComposerImageEncoder.encode(data)
        }).value else {
            problem = "That isn't an image the app can read."
            return
        }
        problem = nil
        if !isFull {
            images.append(ComposerImage(jpeg: encoded.jpeg, preview: encoded.preview))
        }
    }

    /// Adds a video as stills from across it, as many as the tray has room for, at most `ComposerVideo.stills`: an
    /// agent reads pictures, not a film.
    public func add(video url: URL) async {
        imports += 1
        defer { finishImport() }
        guard !isFull else {
            problem = "At most \(Self.limit) screenshots on one message."
            return
        }
        if keepsVideos {
            await addKept(video: url)
            return
        }
        let room = min(ComposerVideo.stills, Self.limit - images.count)
        let stills = await ComposerVideo.stills(of: url, count: room)
        guard !stills.isEmpty else {
            problem = "That video couldn't be read."
            return
        }
        for still in stills {
            await add(still)
        }
    }

    private func addKept(video url: URL) async {
        guard images.count(where: { $0.video != nil }) < videoLimit else {
            problem = videoLimit == 1 ? "At most 1 video on one message." : "At most \(videoLimit) videos on one message."
            return
        }
        // Read from the tray's own copy: the caller's file may be gone before the message is sent.
        guard let kept = await Task.detached(priority: .userInitiated, operation: { ComposerVideo.keep(url) }).value
        else {
            problem = "That video couldn't be read."
            return
        }
        guard let duration = await ComposerVideo.duration(of: kept),
              let poster = await ComposerVideo.stills(of: kept, count: 1).first,
              let encoded = await Task.detached(priority: .userInitiated, operation: {
                  ComposerImageEncoder.encode(poster)
              }).value,
              !isFull
        else {
            await Task.detached(priority: .utility) { try? FileManager.default.removeItem(at: kept) }.value
            problem = isFull ? "At most \(Self.limit) screenshots on one message." : "That video couldn't be read."
            return
        }
        problem = nil
        images.append(ComposerImage(jpeg: encoded.jpeg, preview: encoded.preview,
                                    video: ChatVideoClip(url: kept, duration: duration)))
    }

    public func remove(_ id: ComposerImage.ID) {
        Self.discard(images.filter { $0.id == id })
        images.removeAll { $0.id == id }
        if !isImporting && isEmpty { onEmpty?() }
        problem = nil
    }

    /// Removes the files of the kept videos among `images`: for whoever took them with `take()`, once they are sent
    /// or given up. A picture has no file.
    public nonisolated static func discard(_ images: [ComposerImage]) {
        for video in images.compactMap(\.video) where ComposerVideo.isKept(video.url) {
            try? FileManager.default.removeItem(at: video.url)
        }
    }

    /// Everything in the tray, which empties: the message is on its way.
    public func take() -> [ComposerImage] {
        defer { images = [] }
        problem = nil
        return images
    }

    /// Puts back what `take()` gave, when the send did not go.
    public func restore(_ taken: [ComposerImage]) {
        let all = taken + images
        images = Array(all.prefix(Self.limit))
        Self.discard(Array(all.dropFirst(Self.limit)))
    }

    func failed(_ why: String) {
        problem = why
    }
}

/// Makes a picture small enough to send and for an agent to read whole: at most 1568 px on its long side (the most a
/// Claude model reads without scaling it down), as a JPEG under 1.5 MB, upright, with no metadata.
public enum ComposerImageEncoder {
    public static let maxPixels = 1568
    public static let maxBytes = 1_500_000

    public static func encode(_ data: Data) -> (jpeg: Data, preview: CGImage)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            return nil
        }
        for (pixels, quality) in [(maxPixels, 0.8), (maxPixels, 0.6), (1024, 0.6)] {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: pixels,
            ]
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
                return nil
            }
            let out = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil)
            else {
                return nil
            }
            CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            guard CGImageDestinationFinalize(destination) else {
                return nil
            }
            if out.length <= maxBytes {
                return (out as Data, image)
            }
        }
        return nil
    }
}

/// Stills from a video, evenly across it, each a JPEG that `ComposerImageEncoder` then makes small enough to send.
public enum ComposerVideo {
    public static let stills = 4

    /// How long a video runs; nil if it can't be read.
    public static func duration(of url: URL) async -> Duration? {
        guard let time = try? await AVURLAsset(url: url).load(.duration), time.seconds > 0 else {
            return nil
        }
        return .milliseconds(Int64(time.seconds * 1000))
    }

    /// `count` stills, from the middle of each of `count` equal stretches, upright; none if it can't be read.
    public static func stills(of url: URL, count: Int) async -> [Data] {
        let asset = AVURLAsset(url: url)
        guard count > 0, let duration = try? await asset.load(.duration), duration.seconds > 0 else {
            return []
        }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        let side = CGFloat(ComposerImageEncoder.maxPixels)
        generator.maximumSize = CGSize(width: side, height: side)
        var stills: [Data] = []
        for index in 0..<count {
            let time = CMTimeMultiplyByFloat64(duration, multiplier: (Double(index) + 0.5) / Double(count))
            guard let (image, _) = try? await generator.image(at: time), let jpeg = jpeg(image) else {
                continue
            }
            stills.append(jpeg)
        }
        return stills
    }

    /// Where kept videos wait to be sent: the app's temporary folder, which the system empties in its own time.
    static let keptFolder = FileManager.default.temporaryDirectory
        .appending(path: "AgentChatKit-videos", directoryHint: .isDirectory)

    /// A copy of the video that stays until it is removed, with the same extension; nil if it can't be copied.
    static func keep(_ url: URL) -> URL? {
        let copy = keptFolder.appending(path: UUID().uuidString).appendingPathExtension(url.pathExtension)
        do {
            try FileManager.default.createDirectory(at: keptFolder, withIntermediateDirectories: true)
            try FileManager.default.copyItem(at: url, to: copy)
            return copy
        } catch {
            return nil
        }
    }

    static func isKept(_ url: URL) -> Bool {
        url.deletingLastPathComponent().standardizedFileURL.path == keptFolder.standardizedFileURL.path
    }

    static func jpeg(_ image: CGImage) -> Data? {
        let out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? out as Data : nil
    }
}

/// A video from the photo library, copied where the app can read it.
struct ComposerMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString)
                .appendingPathExtension(received.file.pathExtension)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return ComposerMovie(url: copy)
        }
    }
}

/// Any picture from the photo library or the clipboard, as its bytes.
struct ComposerPicture: Transferable {
    let data: Data

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: .image) { ComposerPicture(data: $0) }
    }
}

/// The screenshots above the field, each with a button that takes it off, and why the last one could not be added. Empty,
/// it takes no room.
struct ComposerAttachmentTray: View {
    @Environment(\.chatTheme) private var theme
    let attachments: ComposerAttachments
    /// The attachment open full screen, from a tap on its thumbnail: the viewer pages through the tray from it.
    @State private var viewing: ComposerImage.ID?

    var body: some View {
        VStack(alignment: .leading, spacing: ChatSpace.xs) {
            if !attachments.images.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: ChatSpace.sm) {
                        ForEach(attachments.images) { image in
                            thumbnail(image)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    .padding(.top, ChatSpace.sm)
                    .padding(.trailing, ChatSpace.sm)
                }
                .scrollIndicators(.hidden)
                .transition(.opacity)
            }
            if let problem = attachments.problem {
                Label(problem, systemImage: theme.symbols.problem)
                    .labelStyle(.chatIconText)
                    .font(theme.font(.footnote))
                    .foregroundStyle(theme.toneBad)
                    .transition(.opacity)
            }
        }
        .animation(ChatMotion.fold, value: attachments.images.map(\.id))
        .animation(ChatMotion.fold, value: attachments.problem)
        .fullScreenCoverOrSheet(isPresented: Binding(get: { viewing != nil }, set: { if !$0 { viewing = nil } })) {
            if let viewing {
                ComposerImageViewer(images: attachments.images, starting: viewing) { self.viewing = nil }
            }
        }
    }

    private func thumbnail(_ image: ComposerImage) -> some View {
        Image(decorative: image.preview, scale: 1)
            .resizable()
            .scaledToFill()
            .frame(width: ChatStyle.attachmentSize, height: ChatStyle.attachmentSize)
            .overlay(alignment: .bottomLeading) {
                if let video = image.video { ChatVideoBadge(duration: video.duration) }
            }
            .clipShape(.rect(cornerRadius: ChatRadius.md, style: .continuous))
            // A light screenshot on the page's grey needs its edge drawn.
            .overlay(RoundedRectangle(cornerRadius: ChatRadius.md, style: .continuous).strokeBorder(theme.line))
            .contentShape(.rect(cornerRadius: ChatRadius.md, style: .continuous))
            .onTapGesture { viewing = image.id }
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: "View") { viewing = image.id }
            .overlay(alignment: .topTrailing) {
                Button {
                    attachments.remove(image.id)
                } label: {
                    Image(systemName: theme.symbols.close)
                        .font(theme.font(.caption2).weight(.bold))
                        .foregroundStyle(Color.primary)
                        .frame(width: ChatStyle.attachmentRemove, height: ChatStyle.attachmentRemove)
                        .background(theme.groundCard, in: .circle)
                        .overlay(Circle().strokeBorder(theme.line))
                }
                .buttonStyle(.plain)
                .offset(x: ChatSpace.xs, y: -ChatSpace.xs)
                .accessibilityLabel(image.video == nil ? "Remove screenshot" : "Remove video")
                .accessibilityIdentifier("composerAttachmentRemove")
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(image.video?.spokenLabel ?? "Screenshot")
            .accessibilityIdentifier("composerAttachment")
    }
}

/// The tray's attachments on the whole screen, as Photos shows them: it opens on the one tapped and pages through the
/// others, saying which it shows ("2 of 4"). Closed by its button or a swipe down.
struct ComposerImageViewer: View {
    let images: [ComposerImage]
    let starting: ComposerImage.ID
    let close: () -> Void

    var body: some View {
        ChatMediaPager(
            pages: images.map { ChatMediaPage(id: $0.id, image: $0.preview, video: $0.video) },
            start: images.firstIndex { $0.id == starting } ?? 0,
            identifiers: .init(
                container: "composerAttachmentViewer", close: "composerAttachmentViewerClose",
                position: "composerAttachmentViewerPosition", previous: "composerAttachmentViewerPrevious",
                next: "composerAttachmentViewerNext"
            ),
            close: close
        )
    }
}

/// The paperclip beside the field: a photo or video from Photos & Videos or from Files, and while the clipboard holds a
/// picture, that one.
struct ComposerAttachButton: View {
    @Environment(\.chatTheme) private var theme
    let attachments: ComposerAttachments
    @State private var clipboard = ClipboardWatch()
    @State private var choosingPhotos = false
    @State private var choosingFiles = false
    @State private var photos: [PhotosPickerItem] = []

    var body: some View {
        SteadyMenu(
            AttachRows.Shown(
                pastes: clipboard.hasPicture, photo: theme.symbols.attachPhoto, file: theme.symbols.attachFile
            ),
            look: theme.symbols.attach,
            perform: { (choice: AttachRows.Choice) in
                switch choice {
                case .paste(let pictures): paste(pictures)
                case .photos: choosingPhotos = true
                case .files: choosingFiles = true
                }
            },
            rows: { AttachRows(shown: $0, choose: $1) },
            face: { Image(systemName: $0).composerGlyph() }
        )
        .modifier(AttachStyle())
        .task { await clipboard.watch() }
        .disabled(attachments.isFull)
        .accessibilityLabel("Attach a screenshot or video")
        .accessibilityIdentifier("composerAttach")
        .photosPicker(
            isPresented: $choosingPhotos, selection: $photos,
            maxSelectionCount: max(1, ComposerAttachments.limit - attachments.images.count),
            matching: .any(of: [.images, .videos])
        )
        .onChange(of: photos) { _, chosen in
            guard !chosen.isEmpty else {
                return
            }
            photos = []
            attachments.importAttachments {
                for item in chosen {
                    if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
                        if let movie = try? await item.loadTransferable(type: ComposerMovie.self) {
                            await attachments.add(video: movie.url)
                            await Task.detached(priority: .utility) {
                                try? FileManager.default.removeItem(at: movie.url)
                            }.value
                        } else {
                            attachments.failed("That video couldn't be loaded.")
                        }
                    } else if let picture = try? await item.loadTransferable(type: ComposerPicture.self) {
                        await attachments.add(picture.data)
                    } else {
                        attachments.failed("That photo couldn't be loaded.")
                    }
                }
            }
        }
        .fileImporter(
            isPresented: $choosingFiles, allowedContentTypes: [.image, .movie], allowsMultipleSelection: true
        ) { result in
            guard case .success(let urls) = result else {
                return
            }
            attachments.importAttachments {
                for url in urls {
                    let scoped = url.startAccessingSecurityScopedResource()
                    if UTType(filenameExtension: url.pathExtension)?.conforms(to: .movie) == true {
                        await attachments.add(video: url)
                        if scoped {
                            url.stopAccessingSecurityScopedResource()
                        }
                        continue
                    }
                    let data = await Task.detached(priority: .userInitiated) { try? Data(contentsOf: url) }.value
                    if scoped {
                        url.stopAccessingSecurityScopedResource()
                    }
                    if let data {
                        await attachments.add(data)
                    } else {
                        attachments.failed("That file couldn't be read.")
                    }
                }
            }
        }
    }
}

extension ComposerAttachButton {
    private func paste(_ pictures: [ComposerPicture]) {
        attachments.importAttachments {
            for picture in pictures {
                await attachments.add(picture.data)
            }
        }
    }
}

/// Apart from the button, and empty: it is the same at each redraw. A style set by a body that is run again was handed to
/// the open menu with new rows, on a busy machine (`SteadyMenu`).
private struct AttachStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .menuIndicator(.hidden)
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
    }
}

/// The paperclip's menu.
struct AttachRows: View {
    static let photosTitle = "Photos & Videos"

    struct Shown: Equatable {
        let pastes: Bool
        let photo: String
        let file: String
    }

    enum Choice {
        case paste([ComposerPicture])
        case photos
        case files
    }

    let shown: Shown
    let choose: (Choice) -> Void

    var body: some View {
        if shown.pastes {
            // "Paste screenshot": the system's Paste control on the phone, which reads the clipboard without asking.
            PasteButton(payloadType: ComposerPicture.self) { choose(.paste($0)) }
                .accessibilityIdentifier("composerAttachPaste")
        }
        Button(Self.photosTitle, systemImage: shown.photo) { choose(.photos) }
            .accessibilityIdentifier("composerAttachPhotos")
        Button("Files", systemImage: shown.file) { choose(.files) }
            .accessibilityIdentifier("composerAttachFiles")
    }
}

/// Whether the clipboard holds a picture, while the paperclip is on screen. Its change count is read each second:
/// another app's copy posts nothing here, and the count is cheap and never asks Jai.
@MainActor
@Observable
final class ClipboardWatch {
    private(set) var hasPicture = false
    @ObservationIgnored private var seen: Int?

    func watch() async {
        while !Task.isCancelled {
            let count = ClipboardPicture.changeCount
            if count != seen {
                seen = count
                hasPicture = ClipboardPicture.isWaiting
            }
            try? await Task.sleep(for: .seconds(1))
        }
    }
}

/// A screenshot on the clipboard: on the phone a picture, on the Mac a picture or a copied image file. Asked without
/// reading it, which on the phone would ask Jai first.
enum ClipboardPicture {
    @MainActor static var changeCount: Int {
        #if os(iOS)
        UIPasteboard.general.changeCount
        #else
        NSPasteboard.general.changeCount
        #endif
    }

    @MainActor static var isWaiting: Bool {
        #if os(iOS)
        UIPasteboard.general.hasImages
        #else
        let board = NSPasteboard.general
        return board.availableType(from: pictureTypes) != nil || imageFile(board) != nil
        #endif
    }

    #if os(macOS)
    private static let pictureTypes: [NSPasteboard.PasteboardType] = [.png, .tiff]

    /// The picture's bytes, when Command-V should attach it rather than paste words.
    static func take() -> Data? {
        let board = NSPasteboard.general
        if let file = imageFile(board) {
            return try? Data(contentsOf: file)
        }
        guard board.string(forType: .string) == nil, let type = board.availableType(from: pictureTypes) else {
            return nil
        }
        return board.data(forType: type)
    }

    private static func imageFile(_ board: NSPasteboard) -> URL? {
        let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
        return urls?.first { UTType(filenameExtension: $0.pathExtension)?.conforms(to: .image) == true }
    }
    #endif
}

#if os(macOS)

/// Command-V with a picture on the clipboard attaches it while the text cursor is in this composer; with words, the
/// field pastes them. It listens while the composer shows and asks where the window's text cursor is, rather than
/// trusting the host's focus flag, which did not follow the Mac's field: ⌘V pasted words only (jai/agentchatkit#10).
struct CommandVPictures: ViewModifier {
    let attachments: ComposerAttachments
    let place: ComposerPlace
    @State private var monitor: Any?

    func body(content: Content) -> some View {
        content
            .onChange(of: ObjectIdentifier(attachments), initial: true) {
                stop()
                start()
            }
            .onDisappear { stop() }
    }

    private func start() {
        guard monitor == nil else {
            return
        }
        let place = place
        let attachments = attachments
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
                  event.charactersIgnoringModifiers == "v", place.holdsTextCursor(of: event.window),
                  let data = ClipboardPicture.take()
            else {
                return event
            }
            attachments.importAttachments { await attachments.add(data) }
            return nil
        }
    }

    private func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
        }
        monitor = nil
    }
}

/// Where the composer is in its window, to tell whether the window's text cursor is in it.
@MainActor
final class ComposerPlace {
    weak var view: NSView?

    func holdsTextCursor(of window: NSWindow?) -> Bool {
        guard let view, let window, view.window === window, let cursor = window.firstResponder as? NSText else {
            return false
        }
        return cursor.convert(cursor.bounds, to: nil).intersects(view.convert(view.bounds, to: nil))
    }

    /// Restores the window's text cursor to this composer's text field when the window is still visible and focus
    /// drifted away right after a Return send.
    func focusTextField() {
        guard let view, let window = view.window, window.isVisible, !holdsTextCursor(of: window),
              let contentView = window.contentView else {
            return
        }
        let composerRect = view.convert(view.bounds, to: nil)
        if let field = Self.textField(in: contentView, intersecting: composerRect) {
            _ = window.makeFirstResponder(field)
        }
    }

    private static func textField(in root: NSView, intersecting rect: NSRect) -> NSTextField? {
        if let field = root as? NSTextField, field.acceptsFirstResponder,
           field.convert(field.bounds, to: nil).intersects(rect) {
            return field
        }
        for subview in root.subviews {
            if let found = textField(in: subview, intersecting: rect) {
                return found
            }
        }
        return nil
    }
}

struct ComposerPlaceView: NSViewRepresentable {
    let place: ComposerPlace

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        place.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        place.view = view
    }
}
#endif
