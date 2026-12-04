# NOOR – نُور (MVP)

نسخة أولية قابلة للبناء والتجربة: تطبيق Flutter + API بـ FastAPI + PostgreSQL عبر Docker Compose.

## الموجود فعلياً في هذه النسخة
- إنشاء حساب وتسجيل دخول بالبريد وكلمة المرور (JWT).
- إرسال منشور نصي أو صورة أو فيديو من الهاتف.
- لا يظهر أي منشور في الخلاصة إلا بعد أن يغيّر مشرف مصرح له حالته إلى `APPROVED`.
- طابور مراجعة للمشرف وسجل قرارات المراجعة.
- واجهة عربية RTL أساسية وخلاصة للمنشورات المقبولة.
- GitHub Actions يبني APK وAAB ويرفعهما كـ Artifacts.

## ما ليس منفذاً بعد — بوضوح
هذه ليست منصة اجتماعية عالمية مكتملة. لا يوجد بعد: تحليل AI فعلي للصوت/الصورة/الفيديو، بث HLS، توصيات متعلمة، تعليقات/إعجابات تفاعلية، متابعة، قصص، رسائل، Google Sign-In، اشتراكات، إشعارات، أو واجهة إدارة ويب. لا تدّعي قواعد الفحص الحالية أنها تكتشف الموسيقى أو العري أو تميّز القرآن والأذان. جميع الوسائط والمنشورات تنتظر مراجعة بشرية؛ فحص النص مجرد قواعد أولية غير كافية لاتخاذ قرار نشر آمن.

## تشغيل الخادم
يتطلب Docker وDocker Compose:

```bash
docker compose up --build -d
```

API: `http://localhost:8000`، والتوثيق التفاعلي: `http://localhost:8000/docs`.

**قبل أي نشر عام:** غيّر `SECRET_KEY` وكلمة مرور PostgreSQL في `docker-compose.yml` إلى أسرار قوية، واستخدم HTTPS، وحدد `CORS_ORIGINS` بدلاً من `*`، وأضف تخزيناً آمناً ونسخاً احتياطية وحدود معدل الطلبات وفحصاً للملفات.

إنشاء مشرف أول بعد تشغيل الحاويات:

```bash
docker compose exec api sh -c 'ADMIN_EMAIL=admin@example.com ADMIN_USERNAME=noor_admin ADMIN_PASSWORD="ضع-كلمة-مرور-قوية-هنا" python -m app.create_admin'
```

ثم يمكن للمشرف استخدام واجهات `/admin/review` و`/admin/posts/{id}/decision?decision=APPROVED&reason=...` مع Bearer token.

## تشغيل Flutter محلياً
```bash
flutter create --platforms=android .
python3 scripts/patch_android.py
flutter pub get
flutter run --dart-define=API_BASE=http://10.0.2.2:8000
```

للهاتف الحقيقي، استخدم عنوان الخادم الذي يمكن للهاتف الوصول إليه، ويفضل HTTPS:
```bash
flutter run --dart-define=API_BASE=https://api.example.com
```

## البناء على GitHub
ارفع محتويات هذا المجلد إلى مستودع GitHub. يعمل Workflow عند `push` أو يدوياً من Actions > Build NOOR Android. نزّل `noor-android-release` من Artifacts. ملف APK غير موقّع بمفتاح نشر خاص؛ مناسب للتجربة والتثبيت الجانبي، وليس إصدار متجر إنتاجياً. يلزم إعداد توقيع Android آمن قبل النشر إلى Google Play.

## ملاحظات تقنية
- قاعدة البيانات الافتراضية محلياً SQLite، بينما Docker Compose يستخدم PostgreSQL.
- الملفات المرفوعة محفوظة في volume خاص، وتُقدم فقط إذا كان المنشور معتمداً.
- حد رفع الوسائط 100MB، والأنواع المقبولة JPEG/PNG/WEBP وMP4/MOV/WEBM.
- يجب إجراء مراجعة أمنية وقانونية واختبارات تحميل وخصوصية قبل إطلاق عام.
