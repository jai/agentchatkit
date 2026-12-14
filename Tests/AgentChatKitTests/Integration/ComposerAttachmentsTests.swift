@testable import AgentChatKit
import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

/// A screenshot on a message: made small enough to send, and the tray's limit. Off the main actor but for the tray, so
/// drawing and encoding pictures never holds up the PR screens' tests, which run on it beside these.
@Suite(.serialized)
struct ComposerAttachmentsTests {
    /// A PNG of stripes, drawn rather than computed pixel by pixel: the suite runs beside PRKit's timing tests, so it
    /// stays cheap.
    private func stripedPNG(width: Int, height: Int) throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        for stripe in stride(from: 0, to: height, by: 40) {
            context.setFillColor(red: CGFloat(stripe % 255) / 255, green: 0.4, blue: 0.6, alpha: 1)
            context.fill(CGRect(x: 0, y: stripe, width: width, height: 20))
        }
        let image = try #require(context.makeImage())
        let out = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return out as Data
    }

    /// A two-second H.264 film of 160×120 frames, written to a temporary file.
    private func film() async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 160, AVVideoHeightKey: 120,
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB,
            kCVPixelBufferWidthKey as String: 160, kCVPixelBufferHeightKey as String: 120,
        ])
        writer.add(input)
        #expect(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<20 {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(5))
            }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, try #require(adaptor.pixelBufferPool), &buffer)
            let pixels = try #require(buffer)
            CVPixelBufferLockBaseAddress(pixels, [])
            memset(CVPixelBufferGetBaseAddress(pixels), Int32(frame * 12), CVPixelBufferGetDataSize(pixels))
            CVPixelBufferUnlockBaseAddress(pixels, [])
            #expect(adaptor.append(pixels, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 10)))
        }
        input.markAsFinished()
        await writer.finishWriting()
        #expect(writer.status == .completed)
        return url
    }

    @Test @MainActor func aVideoBecomesStillsFromAcrossItAsTheTrayHasRoom() async throws {
        let url = try await film()
        defer { try? FileManager.default.removeItem(at: url) }
        let attachments = ComposerAttachments()
        await attachments.add(try stripedPNG(width: 40, height: 40))
        await attachments.add(video: url)
        #expect(attachments.images.count == ComposerAttachments.limit, "three stills fill the room left")
        #expect(attachments.problem == nil)
        #expect(attachments.images.dropFirst().allSatisfy { $0.jpeg.starts(with: [0xFF, 0xD8, 0xFF]) })
        await attachments.add(video: url)
        #expect(attachments.problem != nil, "a full tray takes no more")
    }

    /// The pickers' file does not last: Photos' copy is deleted and a Files URL is closed to the app as soon as the
    /// video is added. A kept video pointed at that file, so there was nothing to play or send.
    @Test @MainActor func aKeptVideoOutlivesTheFileItCameFrom() async throws {
        let url = try await film()
        let attachments = ComposerAttachments()
        attachments.keepsVideos = true
        await attachments.add(video: url)
        try FileManager.default.removeItem(at: url)
        #expect(attachments.problem == nil)
        #expect(attachments.images.count == 1, "one video, not stills")
        let clip = try #require(attachments.images.first?.video)
        #expect(clip.url != url)
        #expect(clip.url.pathExtension == "mov")
        #expect(clip.duration > .seconds(1))
        #expect(FileManager.default.fileExists(atPath: clip.url.path), "the tray kept no file of its own")
        let length = await ComposerVideo.duration(of: clip.url)
        #expect(length != nil, "the kept file does not play")
        ComposerAttachments.discard(attachments.take())
    }

    @Test @MainActor func aKeptVideosFileGoesWhenItIsTakenOffOrDiscardedAndStaysWhileItIsBeingSent() async throws {
        let url = try await film()
        defer { try? FileManager.default.removeItem(at: url) }
        let attachments = ComposerAttachments()
        attachments.keepsVideos = true
        await attachments.add(video: url)
        let removed = try #require(attachments.images.first)
        let removedFile = try #require(removed.video).url
        attachments.remove(removed.id)
        #expect(!FileManager.default.fileExists(atPath: removedFile.path))

        await attachments.add(video: url)
        let taken = attachments.take()
        let sending = try #require(taken.first?.video)
        #expect(FileManager.default.fileExists(atPath: sending.url.path), "taken to be sent, it is still there")
        attachments.restore(taken)
        #expect(FileManager.default.fileExists(atPath: sending.url.path), "put back, it is still there")
        ComposerAttachments.discard(attachments.take())
        #expect(!FileManager.default.fileExists(atPath: sending.url.path))
        #expect(FileManager.default.fileExists(atPath: url.path), "the file it came from is not the tray's to remove")
    }

    @Test @MainActor func aHostsVideoLimitRefusesTheNextVideoAndSaysWhy() async throws {
        let url = try await film()
        defer { try? FileManager.default.removeItem(at: url) }
        let attachments = ComposerAttachments()
        attachments.keepsVideos = true
        attachments.videoLimit = 2
        await attachments.add(video: url)
        await attachments.add(video: url)
        #expect(attachments.images.count == 2)
        #expect(attachments.problem == nil)
        await attachments.add(video: url)
        #expect(attachments.images.count == 2)
        #expect(attachments.problem == "At most 2 videos on one message.")
        await attachments.add(try stripedPNG(width: 40, height: 40))
        #expect(attachments.images.count == 3, "a picture still fits")
        ComposerAttachments.discard(attachments.take())
    }

    @Test @MainActor func aFileThatIsNoVideoSaysSo() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mov")
        try Data("not a film".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let attachments = ComposerAttachments()
        await attachments.add(video: url)
        #expect(attachments.isEmpty)
        #expect(attachments.problem == "That video couldn't be read.")
        attachments.keepsVideos = true
        let kept = (try? FileManager.default.contentsOfDirectory(atPath: ComposerVideo.keptFolder.path).count) ?? 0
        await attachments.add(video: url)
        #expect(attachments.isEmpty)
        #expect(attachments.problem == "That video couldn't be read.")
        #expect(((try? FileManager.default.contentsOfDirectory(atPath: ComposerVideo.keptFolder.path).count) ?? 0) == kept,
                "a file that is no video leaves no copy behind")
    }

    @Test func aBigScreenshotBecomesAJPEGOfAtMost1568PixelsAndUnderTheCap() throws {
        let encoded = try #require(ComposerImageEncoder.encode(try stripedPNG(width: 1_200, height: 2_600)))
        #expect(max(encoded.preview.width, encoded.preview.height) <= ComposerImageEncoder.maxPixels)
        #expect(encoded.jpeg.count <= ComposerImageEncoder.maxBytes)
        #expect(encoded.jpeg.starts(with: [0xFF, 0xD8, 0xFF]))
    }

    @Test func aSmallOneKeepsItsSize() throws {
        let encoded = try #require(ComposerImageEncoder.encode(try stripedPNG(width: 300, height: 200)))
        #expect((encoded.preview.width, encoded.preview.height) == (300, 200))
    }

    @Test func wordsAreNotAnImage() {
        #expect(ComposerImageEncoder.encode(Data("not a picture".utf8)) == nil)
    }

    @Test @MainActor func anEmptyTrayReservesOverlappingImportsUntilTheLastFinishes() async {
        let tray = ComposerAttachments()
        #expect(tray.isEmpty && !tray.isImporting)
        let gate = AsyncStream<Void>.makeStream()
        let delayed = tray.importAttachments {
            for await _ in gate.stream { break }
        }
        #expect(tray.isImporting && tray.isEmpty)
        let failed = tray.importAttachments { await tray.add(Data()) }
        await failed.value
        #expect(tray.isImporting && tray.isEmpty && tray.problem != nil)
        gate.continuation.finish()
        await delayed.value
        #expect(!tray.isImporting && tray.isEmpty)
    }

    @Test @MainActor func aProviderReservesTheTrayBeforeItLoadsAndReleasesOnFailure() async {
        let tray = ComposerAttachments()
        var emptied = 0
        tray.onEmpty = { emptied += 1 }
        let gate = AsyncStream<Void>.makeStream()
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: UTType.image.identifier, visibility: .all) { done in
            Task { @MainActor in
                for await _ in gate.stream { break }
                done(nil, CocoaError(.userCancelled))
            }
            return nil
        }
        let pending = tray.pastePicture(from: provider)
        #expect(tray.isImporting && tray.isEmpty && emptied == 0)
        gate.continuation.finish()
        await pending.value
        #expect(!tray.isImporting && tray.isEmpty && emptied == 1)
    }

    @Test @MainActor func theTrayHoldsFourAndEmptiesWhenTaken() async throws {
        let png = try stripedPNG(width: 40, height: 40)
        let attachments = ComposerAttachments()
        for _ in 0..<5 {
            await attachments.add(png)
        }
        #expect(attachments.images.count == ComposerAttachments.limit)
        #expect(attachments.problem != nil)
        let taken = attachments.take()
        #expect(attachments.isEmpty && taken.count == 4)
        attachments.restore(taken)
        attachments.remove(taken[0].id)
        #expect(attachments.images.map(\.id) == taken.dropFirst().map(\.id))
        await attachments.add(Data("nope".utf8))
        #expect(attachments.problem == "That isn't an image the app can read.")
    }
}
