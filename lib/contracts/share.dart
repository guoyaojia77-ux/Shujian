// 书笺 · 分享契约（主控所有）。
// 分享 = 把内容交给系统分享面板，发给哪个 App、发不发由用户在面板里决定。书笺自己不上传任何东西，
// 所以没有「以链接形式分享」（链接要有服务器存内容）。
import 'dart:io';

abstract interface class Sharer {
  /// 待分享文件放在这里（缓存目录，系统通过 FileProvider 读取）。每次分享前由调用方清空旧文件。
  Future<Directory> shareDir();

  /// 分享一段文字。[chooserTitle] 是系统选 App 面板的标题。
  Future<void> shareText(String text, {required String chooserTitle, String? subject});

  /// 分享一个或多个文件（同一种 [mime]）。文件必须在 [shareDir] 里。
  Future<void> shareFiles(List<File> files, {required String mime, required String chooserTitle, String? subject});

  /// 用别的 App 打开便签里的附件文件（只读）。文件必须在书笺的附件目录里。
  Future<void> openFile(File file, {required String mime, required String chooserTitle});

  /// 把图片存进手机相册里的 [album] 相册（作者 12-19：长图分享要能直接下载到本地）。文件必须在 [shareDir] 里。
  /// 返回存到了哪（给人看的位置，如「Pictures/书笺」）。没权限、写不进去都抛原话，不假装存好了。
  Future<String> saveImagesToGallery(List<File> files, {required String album});
}
