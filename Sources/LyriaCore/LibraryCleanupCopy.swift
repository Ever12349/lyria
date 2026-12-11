import Foundation

/// Settings copy for 「清理本地数据」: thumbnails only, or wipe the library index.
public enum LibraryCleanupCopy {
    public static let rowTitle = "清理本地数据"
    public static let rowDetail = "可清除封面缩略图，或清空我的音乐（不删音频文件）"
    public static let rowButton = "清理…"

    public static let confirmTitle = "清理本地数据"
    public static let confirmMessage =
        "「仅清除封面缩略图」只删显示缓存，下次打开会重建。「清空我的音乐」会清空曲目索引与封面，磁盘上的音频文件不会删除；播放列表里的旧曲目会显示为缺失。正在播放与队列也会停下并清空。"

    public static let clearThumbnails = "仅清除封面缩略图"
    public static let clearLibrary = "清空我的音乐"
    public static let cancel = "取消"

    public static let thumbnailsClearedToast = "已清除封面缩略图"
    public static let libraryClearedToast = "已清空我的音乐"
    public static let libraryClearFailedToast = "清空我的音乐失败"
}
