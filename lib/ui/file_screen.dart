import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../services/document.dart';
import '../services/receive_server.dart';
import 'scope.dart';
import 'theme.dart';
import 'widgets.dart';

/// Customer upload server lives for the whole app session.
ReceiveServer? _server;
final List<ReceivedFile> received = [];

class FileScreen extends StatefulWidget {
  const FileScreen({super.key});
  @override
  State<FileScreen> createState() => _FileScreenState();
}

class _FileScreenState extends State<FileScreen> {
  final link = TextEditingController();
  bool busy = false;
  String? linkMsg;
  bool linkOk = false;
  final List<(String, Uint8List)> images = [];
  String? serverUrl;

  @override
  void initState() {
    super.initState();
    serverUrl = _server?.url;
  }

  Future<void> _wrap(Future<void> Function() f) async {
    setState(() => busy = true);
    try {
      await f();
    } on FormatException catch (e) {
      if (mounted) toast(context, e.message);
    } catch (e) {
      if (mounted) toast(context, 'مش قادر أفتح الملف');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _done() {
    if (mounted) Navigator.pop(context);
  }

  Future<void> pickFiles() => _wrap(() async {
        final a = appRead(context);
        final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png', 'webp', 'bmp', 'gif']);
        if (files.isEmpty) return;
        if (files.length == 1) {
          a.setDoc(SourceDoc.fromBytes(files.first.name, await files.first.xFile.readAsBytes()));
          _done();
          return;
        }
        final all = <Uint8List>[];
        for (final f in files) {
          all.add(await f.xFile.readAsBytes());
        }
        if (all.every(SourceDoc.isImage)) {
          a.setDoc(SourceDoc.fromImages('${files.length} صور', all));
        } else {
          a.setDoc(SourceDoc.fromBytes(files.first.name, all.first));
          if (mounted) toast(context, 'اتفتح أول ملف بس. ضيف الباقي للطابور واحد واحد');
        }
        _done();
      });

  Future<void> pickGallery() => _wrap(() async {
        final picked = await ImagePicker().pickMultiImage();
        if (picked.isEmpty) return;
        for (final x in picked) {
          images.add((x.name, await x.readAsBytes()));
        }
        setState(() {});
      });

  Future<void> camera() => _wrap(() async {
        final x = await ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 92);
        if (x == null) return;
        images.add((x.name, await x.readAsBytes()));
        setState(() {});
      });

  Future<void> openLink() => _wrap(() async {
        if (link.text.trim().isEmpty) return;
        setState(() {
          linkMsg = 'بيحمّل…';
          linkOk = true;
        });
        try {
          final d = await appRead(context).openLink(link.text);
          setState(() => linkMsg = 'لقيته: «${d.name}» · ${d.pageCount} صفحة');
          _done();
        } catch (e) {
          setState(() {
            linkOk = false;
            linkMsg = e is FormatException ? e.message : 'مش قادر أحمّل اللينك. اتأكد إن فيه نت وإن الملف مش خاص';
          });
        }
      });

  Future<void> startServer() async {
    final a = appRead(context);
    _server ??= ReceiveServer((f) {
      received.insert(0, f);
      a.notice = 'ملف جديد من عميل: ${f.name}';
      a.touch();
    });
    final u = await _server!.start();
    setState(() => serverUrl = u);
    if (u == null && mounted) toast(context, 'لازم تكون متوصل بواي فاي');
  }

  void mergeImages(bool fitPaper) {
    if (images.isEmpty) return;
    final a = appRead(context);
    a.setDoc(SourceDoc.fromImages(images.length == 1 ? images.first.$1 : '${images.length} صور', images.map((e) => e.$2).toList(),
        fitPaper: fitPaper ? a.settings.paper : null));
    _done();
  }

  @override
  Widget build(BuildContext context) {
    final a = app(context);
    return Scaffold(
      appBar: AppBar(title: const Text('اختار الملف'), bottom: busy ? const PreferredSize(preferredSize: Size.fromHeight(3), child: LinearProgressIndicator(minHeight: 3)) : null),
      body: ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 24), children: [
        Material(
          color: C.blue,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            borderRadius: BorderRadius.circular(20),
            onTap: busy ? null : pickFiles,
            child: const Padding(
              padding: EdgeInsets.all(20),
              child: Row(children: [
                IconBox(Icons.upload_file, bg: Color(0x29FFFFFF), fg: Colors.white, size: 52),
                SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('من ملفات الجهاز', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: Colors.white)),
                    Text('PDF · صور · أكتر من ملف مرة واحدة', style: TextStyle(fontSize: 13, color: Color(0xFFDCE5FF))),
                  ]),
                ),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 12),
        Row(children: [
          if (!Platform.isWindows) ...[
            Expanded(child: _Tile(Icons.photo_library_outlined, 'معرض الصور', pickGallery)),
            const SizedBox(width: 8),
            Expanded(child: _Tile(Icons.photo_camera_outlined, 'صوّر مستند', camera)),
            const SizedBox(width: 8),
          ],
          Expanded(child: _Tile(Icons.qr_code_2, 'استلام من عميل', startServer)),
        ]),
        const SizedBox(height: 12),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Lbl('افتح من لينك'),
            const Sub('فيسبوك · ملف PDF · جوجل درايف (محتاج نت)'),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: link,
                  textDirection: TextDirection.ltr,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(hintText: 'الصق اللينك هنا'),
                  onSubmitted: (_) => openLink(),
                ),
              ),
              const SizedBox(width: 8),
              Btn('افتح', onTap: busy ? null : openLink),
            ]),
            if (linkMsg != null) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: linkOk ? C.okSoft : C.badSoft, borderRadius: BorderRadius.circular(10)),
                child: Text(linkMsg!, style: TextStyle(fontSize: 13, color: linkOk ? C.ok : C.bad)),
              ),
            ],
          ]),
        ),
        const SizedBox(height: 12),
        if (serverUrl != null || received.isNotEmpty)
          AppCard(
            color: C.navy,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Text('استقبل ملفات العملاء على طول', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white)),
              const SizedBox(height: 10),
              if (serverUrl != null)
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
                    child: QrImageView(data: serverUrl!, size: 124, padding: EdgeInsets.zero),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Text('العميل يمسح الكود من موبايله وهو على واي فاي المحل، ويرفع الملف. من غير نت.', style: TextStyle(fontSize: 13, color: Color(0xFFD5DDF0))),
                      const SizedBox(height: 6),
                      SelectableText(serverUrl!, textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 12, color: Color(0xFF9DB6FF))),
                      const SizedBox(height: 6),
                      const Text('أو يبعته واتساب وإنت تختار «مشاركة ← Printivo».', style: TextStyle(fontSize: 13, color: Color(0xFFD5DDF0))),
                    ]),
                  ),
                ]),
              for (final f in received.take(6))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.description_outlined, color: C.orange),
                  title: Text(f.name, style: const TextStyle(color: Colors.white)),
                  subtitle: Text(TimeOfDay.fromDateTime(f.at).format(context), style: const TextStyle(color: Color(0xFFAFC0E6))),
                  trailing: const Text('افتح', style: TextStyle(color: C.orange, fontWeight: FontWeight.w700)),
                  onTap: () => _wrap(() async {
                    await a.openPath(f.path);
                    _done();
                  }),
                ),
            ]),
          ),
        if (serverUrl != null || received.isNotEmpty) const SizedBox(height: 12),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [const Lbl('دمج صور في PDF واحد'), const Spacer(), if (images.isNotEmpty) const Sub('اسحب لترتيبها')]),
            const SizedBox(height: 8),
            if (images.isEmpty)
              const Sub('اختار صور من المعرض أو صوّر مستندات، وهتظهر هنا عشان تدمجها')
            else
              SizedBox(
                height: 110,
                child: ReorderableListView.builder(
                  scrollDirection: Axis.horizontal,
                  itemCount: images.length,
                  onReorderItem: (o, n) => setState(() {
                    images.insert(n, images.removeAt(o));
                  }),
                  itemBuilder: (_, i) => Padding(
                    key: ValueKey(images[i]),
                    padding: const EdgeInsets.only(left: 8),
                    child: Stack(children: [
                      ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.memory(images[i].$2, width: 80, height: 106, fit: BoxFit.cover, cacheWidth: 200)),
                      Positioned(top: 4, right: 4, child: CircleAvatar(radius: 11, backgroundColor: C.blue, child: Text('${i + 1}', style: const TextStyle(fontSize: 11, color: Colors.white)))),
                      Positioned(
                        bottom: 0,
                        left: 0,
                        child: IconButton(
                          tooltip: 'شيل',
                          icon: const Icon(Icons.close, size: 18, color: Colors.white, shadows: [Shadow(blurRadius: 4)]),
                          onPressed: () => setState(() => images.removeAt(i)),
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: Btn(images.isEmpty ? 'دمج الصور' : 'دمج ${images.length} صور', onTap: images.isEmpty ? null : () => mergeImages(false))),
              const SizedBox(width: 8),
              Btn('صورة لكل ورقة', secondary: true, onTap: images.isEmpty ? null : () => mergeImages(true)),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _Tile extends StatelessWidget {
  final IconData icon;
  final String text;
  final VoidCallback onTap;
  const _Tile(this.icon, this.text, this.onTap);
  @override
  Widget build(BuildContext context) => AppCard(
        onTap: onTap,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
        child: Column(children: [IconBox(icon), const SizedBox(height: 6), Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600))]),
      );
}

