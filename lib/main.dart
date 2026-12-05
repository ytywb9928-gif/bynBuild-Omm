import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:image_picker/image_picker.dart';

// عنوان الخادم الافتراضي: يُقرأ من الملف server_url.txt أثناء البناء (انظر build.yml).
const defaultBase = String.fromEnvironment('API_BASE', defaultValue: '');
const green = Color(0xFF087F5B);

void main() => runApp(const NoorApp());

class ApiError implements Exception {
  final String message; ApiError(this.message);
  @override String toString() => message;
}

class Api {
  static String? token;
  static String base = normalize(defaultBase) ?? '';

  /// ينظّف أي نص ويستخرج رابط http(s) سليماً؛ يُرجع null إذا تعذّر.
  /// يعالج الأقواس والروابط بصيغة Markdown والمسافات والعلامات الزائدة.
  static String? normalize(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return null;
    final m = RegExp(r'https?://[^\s\[\]()<>"\x27]+', caseSensitive: false).firstMatch(s);
    if (m != null) { s = m.group(0)!; }
    else {
      s = s.replaceAll(RegExp(r'[\s\[\]()<>"\x27]'), '');
      if (s.isEmpty) return null;
      s = (s.startsWith('localhost') || RegExp(r'^\d{1,3}(\.\d{1,3}){3}').hasMatch(s) ? 'http://' : 'https://') + s;
    }
    while (s.endsWith('/')) { s = s.substring(0, s.length - 1); }
    final u = Uri.tryParse(s);
    if (u == null || !u.hasAuthority || u.host.isEmpty || (u.scheme != 'http' && u.scheme != 'https')) return null;
    return u.toString().replaceAll(RegExp(r'/+$'), '');
  }

  static Uri uri(String path) {
    final u = Uri.tryParse('$base${path.startsWith('/') ? path : '/$path'}');
    if (base.isEmpty || u == null || !u.hasAuthority) throw ApiError('عنوان الخادم غير صالح. افتح الإعدادات المتقدمة (اضغط مطولاً على الشعار) وصحّحه.');
    return u;
  }

  static Future<void> loadBase() async {
    final p = await SharedPreferences.getInstance();
    await p.remove('api_base'); // مفتاح قديم قد يحتوي رابطاً تالفاً
    final o = p.getString('api_base_override');
    final n = o == null ? null : normalize(o);
    base = n ?? (normalize(defaultBase) ?? '');
  }
  /// يحفظ عنواناً مخصصاً؛ نص فارغ = العودة للافتراضي. يُرجع false إذا كان الرابط غير صالح.
  static Future<bool> saveBase(String v) async {
    final p = await SharedPreferences.getInstance();
    if (v.trim().isEmpty) { await p.remove('api_base_override'); base = normalize(defaultBase) ?? ''; return true; }
    final n = normalize(v); if (n == null) return false;
    await p.setString('api_base_override', n); base = n; return true;
  }
  static Future<bool> ping({int seconds = 8}) async {
    try { final r = await http.get(uri('/health')).timeout(Duration(seconds: seconds)); return r.statusCode == 200; } catch (_) { return false; }
  }
  /// يوقظ الخادم المجاني النائم دون انتظار النتيجة.
  static void wake() { if (base.isNotEmpty) { ping(seconds: 60); } }

  static Map<String, String> get headers => {if (token != null) 'Authorization': 'Bearer $token'};

  static Future<Map<String, dynamic>> request(String path, {String method = 'GET', Map<String, dynamic>? body}) async {
    if (base.isEmpty) throw ApiError('الخادم غير مُعدّ في هذه النسخة. تواصل مع مطوّر التطبيق.');
    final target = uri(path);
    http.Response? res;
    for (var attempt = 1; attempt <= 3; attempt++) {
      try {
        final req = http.Request(method, target)..headers.addAll({...headers, if (body != null) 'Content-Type': 'application/json'});
        if (body != null) req.body = jsonEncode(body);
        res = await http.Response.fromStream(await req.send().timeout(const Duration(seconds: 30)));
        if (res.statusCode == 502 || res.statusCode == 503 || res.statusCode == 504) { res = null; throw TimeoutException('sleeping'); }
        break;
      } catch (_) {
        res = null;
        if (attempt < 3) { await Future.delayed(const Duration(seconds: 6)); }
      }
    }
    if (res == null) throw ApiError('الخادم يستيقظ أو غير متاح حالياً ⏳\nالخوادم المجانية قد تحتاج حتى دقيقة للاستيقاظ. انتظر قليلاً ثم أعد المحاولة، وتأكد من اتصالك بالإنترنت.');
    Map<String, dynamic> data;
    try { data = res.body.isEmpty ? <String, dynamic>{} : jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>; }
    catch (_) { throw ApiError('رد غير مفهوم من الخادم (${res.statusCode}). حاول لاحقاً.'); }
    if (res.statusCode >= 400) {
      final dt = data['detail'];
      throw ApiError(dt is String ? dt : (res.statusCode == 401 ? 'البريد أو كلمة المرور غير صحيحة' : 'تحقق من البيانات المدخلة'));
    }
    return data;
  }
}

class NoorApp extends StatelessWidget {
  const NoorApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'NOOR', debugShowCheckedModeBanner: false,
    theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: green), scaffoldBackgroundColor: const Color(0xFFF7FAF8), useMaterial3: true, fontFamily: 'Roboto'),
    supportedLocales: const [Locale('ar'), Locale('en'), Locale('fr')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: const Directionality(textDirection: TextDirection.rtl, child: Gate()),
  );
}

class Gate extends StatefulWidget { const Gate({super.key}); @override State<Gate> createState() => _GateState(); }
class _GateState extends State<Gate> {
  bool loading = true;
  @override void initState() { super.initState(); _init(); }
  Future<void> _init() async { final p = await SharedPreferences.getInstance(); Api.token = p.getString('token'); await Api.loadBase(); Api.wake(); if (mounted) setState(() => loading = false); }
  @override Widget build(BuildContext context) => loading ? const Scaffold(body: Center(child: CircularProgressIndicator())) : Api.token == null ? const AuthPage() : const HomePage();
}

class AuthPage extends StatefulWidget { const AuthPage({super.key}); @override State<AuthPage> createState() => _AuthPageState(); }
class _AuthPageState extends State<AuthPage> {
  final email = TextEditingController(), password = TextEditingController(), username = TextEditingController();
  bool register = false, busy = false;
  Future<void> submit() async {
    setState(() => busy = true);
    try {
      final d = await Api.request(register ? '/auth/register' : '/auth/login', method: 'POST', body: register ? {'email': email.text.trim(), 'username': username.text.trim(), 'password': password.text} : {'email': email.text.trim(), 'password': password.text});
      Api.token = d['access_token']; final p = await SharedPreferences.getInstance(); await p.setString('token', Api.token!);
      if (mounted) Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const HomePage()));
    } catch (e) { if (mounted) _message(e.toString()); } finally { if (mounted) setState(() => busy = false); }
  }
  void _message(String s) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  Future<void> advancedDialog() async {
    final c = TextEditingController(text: Api.base);
    await showDialog(context: context, builder: (ctx) => Directionality(textDirection: TextDirection.rtl, child: AlertDialog(
      title: const Text('إعدادات متقدمة'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('عنوان الخادم (اتركه فارغاً للعودة إلى الافتراضي).'),
        const SizedBox(height: 10),
        TextField(controller: c, keyboardType: TextInputType.url, textDirection: TextDirection.ltr, decoration: const InputDecoration(hintText: 'https://...')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
        FilledButton(onPressed: () async {
          final ok = await Api.saveBase(c.text);
          if (!ok) { _message('الرابط غير صالح، تأكد من كتابته بشكل صحيح'); return; }
          if (ctx.mounted) Navigator.pop(ctx);
          _message('جارٍ اختبار الاتصال...'); final alive = await Api.ping(seconds: 45);
          if (mounted) { setState(() {}); _message(alive ? 'الاتصال بالخادم ناجح ✅' : 'تم الحفظ لكن الخادم لا يستجيب بعد (قد يكون نائماً) ⏳'); }
        }, child: const Text('حفظ')),
      ],
    )));
  }
  @override void initState() { super.initState(); Api.wake(); }
  @override Widget build(BuildContext context) => Scaffold(body: Center(child: SingleChildScrollView(padding: const EdgeInsets.all(26), child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
    GestureDetector(onLongPress: advancedDialog, child: ClipRRect(borderRadius: BorderRadius.circular(28), child: Image.asset('assets/brand/logo.png', width: 110, height: 110))), const SizedBox(height: 8), const Text('NOOR نُور', style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold, color: green)), const Text('تواصل يُنير حياتك | CONNECT WITH LIGHT'), const SizedBox(height: 32),
    if (register) TextField(controller: username, decoration: const InputDecoration(labelText: 'اسم المستخدم', prefixIcon: Icon(Icons.person))),
    TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'البريد الإلكتروني', prefixIcon: Icon(Icons.email))), const SizedBox(height: 12),
    TextField(controller: password, obscureText: true, decoration: const InputDecoration(labelText: 'كلمة المرور', prefixIcon: Icon(Icons.lock))), const SizedBox(height: 22),
    SizedBox(width: double.infinity, child: FilledButton(onPressed: busy ? null : submit, child: busy ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : Text(register ? 'إنشاء حساب' : 'تسجيل الدخول'))),
    if (busy) const Padding(padding: EdgeInsets.only(top: 10), child: Text('جارٍ الاتصال بالخادم... قد يستغرق حتى دقيقة إن كان نائماً', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey))),
    TextButton(onPressed: () => setState(() => register = !register), child: Text(register ? 'لديك حساب؟ تسجيل الدخول' : 'مستخدم جديد؟ إنشاء حساب')),
    const Padding(padding: EdgeInsets.only(top: 16), child: Text('نسخة تجريبية أولية • العربية', style: TextStyle(color: Colors.grey)))
  ]))));
}

class HomePage extends StatefulWidget { const HomePage({super.key}); @override State<HomePage> createState() => _HomePageState(); }
class _HomePageState extends State<HomePage> {
  int tab = 0; bool loading = true; List posts = []; final picker = ImagePicker();
  List notes = []; Set<String> seen = {}; Timer? timer; bool firstPoll = true;
  int get unseen => notes.where((n) => !seen.contains('${n['id']}')).length;
  @override void initState() { super.initState(); refresh(); _loadSeen().then((_) { pollNotes(); timer = Timer.periodic(const Duration(seconds: 20), (_) => pollNotes()); }); }
  @override void dispose() { timer?.cancel(); super.dispose(); }
  Future<void> _loadSeen() async { final p = await SharedPreferences.getInstance(); seen = (p.getStringList('seen_notes') ?? []).toSet(); }
  bool polling = false;
  Future<void> pollNotes() async {
    if (polling) return; polling = true;
    try {
      final d = await Api.request('/notifications'); final items = d['items'] as List;
      final fresh = items.where((n) => !seen.contains('${n['id']}')).toList();
      if (mounted) setState(() => notes = items);
      if (fresh.isNotEmpty && mounted) { _msg('🔔 ${fresh.first['title']}'); if (fresh.any((n) => n['type'] == 'approved')) refresh(); }
    } catch (_) {} finally { polling = false; }
  }
  Future<void> openNotes() async {
    await showModalBottomSheet(context: context, isScrollControlled: true, builder: (ctx) => Directionality(textDirection: TextDirection.rtl, child: SafeArea(child: Padding(padding: const EdgeInsets.all(16), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Text('الإشعارات', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)), const SizedBox(height: 8),
      if (notes.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('لا توجد إشعارات بعد.'))) else Flexible(child: ListView(shrinkWrap: true, children: [for (final n in notes) ListTile(leading: Icon(n['type'] == 'approved' ? Icons.check_circle : Icons.cancel, color: n['type'] == 'approved' ? green : Colors.red), title: Text('${n['title']}'), subtitle: Text('${n['body']}', maxLines: 2, overflow: TextOverflow.ellipsis), trailing: seen.contains('${n['id']}') ? null : const Icon(Icons.circle, size: 10, color: Colors.red))])),
    ])))));
    seen.addAll(notes.map((n) => '${n['id']}')); final p = await SharedPreferences.getInstance(); await p.setStringList('seen_notes', seen.toList()); if (mounted) setState(() {});
  }
  Future<void> refresh() async { try { final d = await Api.request('/posts/feed'); posts = d['items'] as List; } catch (e) { _msg(e.toString()); } if (mounted) setState(() => loading = false); }
  void _msg(String s) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  Future<void> createPost() async {
    final text = TextEditingController(); XFile? media;
    await showModalBottomSheet(context: context, isScrollControlled: true, builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) => Padding(padding: EdgeInsets.only(left: 20,right: 20,top: 20,bottom: MediaQuery.of(ctx).viewInsets.bottom+20), child: Column(mainAxisSize: MainAxisSize.min, children: [const Text('منشور جديد', style: TextStyle(fontSize: 20,fontWeight: FontWeight.bold)), TextField(controller: text, maxLines: 4, decoration: const InputDecoration(hintText: 'شارك شيئاً نافعاً...')), const SizedBox(height: 12), Row(children: [TextButton.icon(onPressed: () async { final f = await picker.pickImage(source: ImageSource.gallery); if (f != null) setSheet(() => media=f); }, icon: const Icon(Icons.image), label: const Text('صورة')), TextButton.icon(onPressed: () async { final f = await picker.pickVideo(source: ImageSource.gallery); if (f != null) setSheet(() => media=f); }, icon: const Icon(Icons.video_library), label: const Text('فيديو')), if(media!=null) const Icon(Icons.check_circle,color:green)]), const SizedBox(height: 12), SizedBox(width: double.infinity, child: FilledButton(onPressed: () async { Navigator.pop(ctx); try { if(media == null) { await Api.request('/posts',method:'POST',body:{'text':text.text}); } else { final req=http.MultipartRequest('POST',Api.uri('/posts/media')); req.headers.addAll(Api.headers); req.fields['text']=text.text; req.files.add(await http.MultipartFile.fromPath('file',media!.path)); final r=await http.Response.fromStream(await req.send()); if(r.statusCode>=400) throw Exception(r.body); } _msg('تم النشر ✅ (قد يخضع للمراجعة إن احتاج)'); await refresh(); } catch(e){_msg(e.toString());} }, child: const Text('نشر')))]))));
  }
  Future<void> logout() async { final p=await SharedPreferences.getInstance(); await p.remove('token'); Api.token=null; if(mounted) Navigator.pushReplacement(context,MaterialPageRoute(builder:(_)=>const AuthPage())); }
  @override Widget build(BuildContext context) => Scaffold(appBar: AppBar(title: Row(children:[ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.asset('assets/brand/logo.png', width: 32, height: 32)),const SizedBox(width:8),Text('NOOR',style:TextStyle(fontWeight:FontWeight.bold,color:green))]), actions:[IconButton(onPressed:openNotes,icon:Badge(isLabelVisible:unseen>0,label:Text('$unseen'),child:const Icon(Icons.notifications_outlined))),IconButton(onPressed:refresh,icon:const Icon(Icons.refresh)),IconButton(onPressed:logout,icon:const Icon(Icons.logout))]),
    body: tab==0 ? RefreshIndicator(onRefresh:refresh, child: loading?const Center(child:CircularProgressIndicator()):posts.isEmpty?ListView(children:const [SizedBox(height:150),Center(child:Text('لا توجد منشورات منشورة بعد.'))]):ListView.builder(itemCount:posts.length,itemBuilder:(c,i)=>PostCard(post:posts[i]))) : const Center(child:Text('ملفك الشخصي — قيد التوسعة في النسخة التالية')),
    floatingActionButton: FloatingActionButton.extended(onPressed:createPost,icon:const Icon(Icons.add),label:const Text('نشر')),
    bottomNavigationBar:NavigationBar(selectedIndex:tab,onDestinationSelected:(v)=>setState(()=>tab=v),destinations:const [NavigationDestination(icon:Icon(Icons.home_outlined),label:'الرئيسية'),NavigationDestination(icon:Icon(Icons.person_outline),label:'حسابي')]),
  );
}

class PostCard extends StatelessWidget {
  final Map post; const PostCard({super.key,required this.post});
  @override Widget build(BuildContext context) => Card(margin:const EdgeInsets.symmetric(horizontal:12,vertical:7),clipBehavior:Clip.antiAlias, child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[Row(children:[const CircleAvatar(backgroundColor:Color(0xFFE3F2EC),child:Icon(Icons.person,color:green)),const SizedBox(width:10),Expanded(child:Text('@${post['username']??'noor_user'}',style:const TextStyle(fontWeight:FontWeight.bold))),const Icon(Icons.more_horiz)]),const SizedBox(height:12),Text(post['text']??''),if(post['media_url']!=null) Padding(padding:const EdgeInsets.only(top:10),child:Text('مرفق: ${post['media_type']}',style:const TextStyle(color:green))),const Divider(),Row(children:[const Icon(Icons.favorite_border),const SizedBox(width:5),Text('${post['likes']??0}'),const SizedBox(width:20),const Icon(Icons.mode_comment_outlined),const SizedBox(width:5),const Text('تعليق')])])));
}
