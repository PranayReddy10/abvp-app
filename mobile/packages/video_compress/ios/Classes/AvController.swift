
import AVFoundation
import MobileCoreServices

class AvController: NSObject {
    public func getVideoAsset(_ url:URL)->AVURLAsset {
        return AVURLAsset(url: url)
    }
    
    public func getTrack(_ asset: AVURLAsset)->AVAssetTrack? {
        var track : AVAssetTrack? = nil
        let group = DispatchGroup()
        group.enter()
        asset.loadValuesAsynchronously(forKeys: ["tracks"], completionHandler: {
            var error: NSError? = nil;
            let status = asset.statusOfValue(forKey: "tracks", error: &error)
            if (status == .loaded) {
                track = asset.tracks(withMediaType: AVMediaType.video).first
            }
            group.leave()
        })
        group.wait()
        return track
    }
    
    public func getVideoOrientation(_ path:String)-> Int? {
        let url = Utility.getPathUrl(path)
        let asset = getVideoAsset(url)
        guard let track = getTrack(asset) else {
            return nil
        }
        // Split into plain CGFloat values so Xcode's compiler does not time out on this check.
        let size: CGSize = track.naturalSize
        let txf: CGAffineTransform = track.preferredTransform
        let w: CGFloat = size.width
        let h: CGFloat = size.height
        let tx: CGFloat = txf.tx
        let ty: CGFloat = txf.ty
        let zero: CGFloat = 0
        if w == tx, h == ty {
            return 0
        }
        if tx == zero, ty == zero {
            return 90
        }
        if tx == zero, ty == w {
            return 180
        }
        return 270
    }
    
    public func getMetaDataByTag(_ asset:AVAsset,key:String)->String {
        for item in asset.commonMetadata {
            if item.commonKey?.rawValue == key {
                return item.stringValue ?? "";
            }
        }
        return ""
    }
}
