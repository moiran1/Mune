import Foundation

enum AudioContainer {
    static func sniff(_ data: Data) -> String? {
        guard data.count >= 4 else { return nil }
        let b = [UInt8](data.prefix(min(data.count, 1024 * 128)))
        // fLaC
        if b[0] == 0x66 && b[1] == 0x4C && b[2] == 0x61 && b[3] == 0x43 {
            return "flac"
        }
        // OggS
        if b[0] == 0x4F && b[1] == 0x67 && b[2] == 0x67 && b[3] == 0x53 {
            return "ogg"
        }
        // RIFF WAVE
        if b.count >= 12 &&
            b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46 &&
            b[8] == 0x57 && b[9] == 0x41 && b[10] == 0x56 && b[11] == 0x45 {
            return "wav"
        }
        // MP4 / M4A (ftyp)
        if b.count >= 8 &&
            b[4] == 0x66 && b[5] == 0x74 && b[6] == 0x79 && b[7] == 0x70 {
            return "m4a"
        }
        // ID3 tag
        if b.count >= 10 && b[0] == 0x49 && b[1] == 0x44 && b[2] == 0x33 {
            let tagSize = (Int(b[6] & 0x7F) << 21) |
                (Int(b[7] & 0x7F) << 14) |
                (Int(b[8] & 0x7F) << 7) |
                Int(b[9] & 0x7F)
            let bodyStart = 10 + tagSize
            if bodyStart + 4 <= b.count &&
                b[bodyStart] == 0x66 && b[bodyStart + 1] == 0x4C &&
                b[bodyStart + 2] == 0x61 && b[bodyStart + 3] == 0x43 {
                return "flac"
            }
            return "mp3"
        }
        // MPEG / ADTS frame sync
        if b[0] == 0xFF && (b[1] & 0xE0) == 0xE0 {
            let layer = (b[1] >> 1) & 0x03
            return layer == 0 ? "aac" : "mp3"
        }
        return nil
    }

    static func mimeType(forExtension ext: String) -> String {
        switch ext.lowercased() {
        case "flac": return "audio/flac"
        case "mp3": return "audio/mpeg"
        case "m4a", "mp4": return "audio/mp4"
        case "ogg": return "audio/ogg"
        case "wav": return "audio/wav"
        case "aac": return "audio/aac"
        default: return "application/octet-stream"
        }
    }
}
