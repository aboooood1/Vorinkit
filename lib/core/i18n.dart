import 'package:flutter/widgets.dart' show TextDirection;

/// Simple map-based localisation for the main app chrome (tabs, home,
/// settings, onboarding, common buttons) in English, Urdu and Arabic.
///
/// Honest scope: tool names, tool descriptions and in-tool screens stay
/// in English for now — Settings says so plainly. Urdu/Arabic are RTL.
class VkStrings {
  final String lang;
  const VkStrings._(this.lang);

  static VkStrings of(String? lang) =>
      VkStrings._(const {'en', 'ur', 'ar'}.contains(lang) ? lang! : 'en');

  bool get isRtl => lang == 'ur' || lang == 'ar';
  TextDirection get direction => isRtl ? TextDirection.rtl : TextDirection.ltr;

  String _pick(String en, String ur, String ar) => switch (lang) {
    'ur' => ur,
    'ar' => ar,
    _ => en,
  };

  // Tabs / chrome
  String get home => _pick('Home', 'ہوم', 'الرئيسية');
  String get tools => _pick('Tools', 'ٹولز', 'الأدوات');
  String get history => _pick('History', 'ہسٹری', 'السجل');
  String get settings => _pick('Settings', 'سیٹنگز', 'الإعدادات');
  String get search => _pick('Search', 'تلاش', 'بحث');
  String get searchHint =>
      _pick('Search 431 tools', '431 ٹولز تلاش کریں', 'ابحث في 431 أداة');
  String get searchToolsHint =>
      _pick('Search tools', 'ٹولز تلاش کریں', 'ابحث في الأدوات');
  String get private => _pick('Private', 'نجی', 'خاص');
  String get favorites => _pick('FAVORITES', 'پسندیدہ', 'المفضلة');
  String get allTools => _pick('All tools', 'تمام ٹولز', 'كل الأدوات');
  String get all => _pick('All', 'تمام', 'الكل');
  String get clearAll => _pick('Clear all', 'سب صاف کریں', 'مسح الكل');
  String get clear => _pick('Clear', 'صاف کریں', 'مسح');
  String get keep => _pick('Keep', 'رکھیں', 'إبقاء');
  String get cancel => _pick('Cancel', 'منسوخ', 'إلغاء');
  String get delete => _pick('Delete', 'حذف کریں', 'حذف');
  String get back => _pick('Back', 'واپس', 'رجوع');
  String get close => _pick('Close', 'بند کریں', 'إغلاق');
  String get next => _pick('Next', 'اگلا', 'التالي');
  String get skip => _pick('Skip', 'چھوڑیں', 'تخطي');
  String get getStarted => _pick('Get started', 'شروع کریں', 'ابدأ الآن');
  String get newTask => _pick('New task', 'نیا کام', 'مهمة جديدة');
  String get recent => _pick('RECENT', 'حالیہ', 'الأخيرة');
  String get toolsOffline => _pick(
    '431 tools · offline',
    '431 ٹولز · آف لائن',
    '431 أداة · دون اتصال',
  );
  String get headlineA => _pick('Every tool.\n', 'ہر ٹول۔\n', 'كل أداة.\n');
  String get headlineB =>
      _pick('On your phone.', 'آپ کے فون پر۔', 'على هاتفك.');
  String homeSubtitle(bool ads) => ads
      ? _pick(
          'Tools work on your phone; ads need internet, and extra packs download from GitHub only when you tap Download. Speech tools may use your phone maker’s service. Files are never uploaded.',
          'ٹولز آپ کے فون پر چلتے ہیں؛ اشتہارات کے لیے انٹرنیٹ چاہیے، اور اضافی پیکس صرف تب GitHub سے ڈاؤن لوڈ ہوتے ہیں جب آپ ڈاؤن لوڈ دبائیں۔ اسپیچ ٹولز فون بنانے والی کمپنی کی سروس استعمال کر سکتے ہیں۔ فائلیں کبھی اپ لوڈ نہیں ہوتیں۔',
          'تعمل الأدوات على هاتفك؛ تحتاج الإعلانات إلى الإنترنت، وتُنزَّل الحزم الإضافية من GitHub فقط عندما تضغط تنزيل. قد تستخدم أدوات الكلام خدمة صانع هاتفك. لا تُرفع ملفاتك أبدًا.',
        )
      : _pick(
          'Tools work on your phone; this version has no ads, and internet is used only when you download an extra pack from GitHub. Speech tools may use your phone maker’s service. Files are never uploaded.',
          'ٹولز آپ کے فون پر چلتے ہیں؛ اس ورژن میں اشتہارات نہیں، اور انٹرنیٹ صرف تب استعمال ہوتا ہے جب آپ GitHub سے اضافی پیک ڈاؤن لوڈ کریں۔ اسپیچ ٹولز فون بنانے والی کمپنی کی سروس استعمال کر سکتے ہیں۔ فائلیں کبھی اپ لوڈ نہیں ہوتیں۔',
          'تعمل الأدوات على هاتفك؛ هذا الإصدار بلا إعلانات، ويُستخدم الإنترنت فقط عندما تنزّل حزمة إضافية من GitHub. قد تستخدم أدوات الكلام خدمة صانع هاتفك. لا تُرفع ملفاتك أبدًا.',
        );
  String noMatch(String q) => _pick(
    'No tools match "$q"',
    '"$q" سے کوئی ٹول نہیں ملا',
    'لا توجد أدوات تطابق "$q"',
  );
  String results(int n) =>
      _pick('$n result${n == 1 ? '' : 's'}', '$n نتائج', '$n نتيجة');
  String toolsOnPhone(int n) => _pick(
    '$n tools · on your phone',
    '$n ٹولز · آپ کے فون پر',
    '$n أداة · على هاتفك',
  );
  String get clearSearch => _pick('Clear search', 'تلاش صاف کریں', 'مسح البحث');
  String favoriteTool(String name, bool fav) => fav
      ? _pick(
          'Remove $name from favorites',
          '$name پسندیدہ سے ہٹائیں',
          'إزالة $name من المفضلة',
        )
      : _pick(
          'Add $name to favorites',
          '$name پسندیدہ میں شامل کریں',
          'إضافة $name إلى المفضلة',
        );

  // Tool of the day / tip / packs note
  String get toolOfDay => _pick('Tool of the day', 'آج کا ٹول', 'أداة اليوم');
  String get tipLabel => _pick('Tip', 'مشورہ', 'نصيحة');
  String get packsNote => _pick(
    '39 extra tools need a future pack — see what is coming',
    '39 اضافی ٹولز کے لیے مستقبل کا پیک چاہیے — دیکھیں کیا آ رہا ہے',
    'تحتاج 39 أداة إضافية إلى حزمة مستقبلية — اطّلع على القادم',
  );

  List<String> get tips => switch (lang) {
    'ur' => const [
      'کسی ٹول پر ستارہ لگائیں، وہ ہوم پر پسندیدہ میں آ جائے گا۔',
      'تصویر شیئر کرنے سے پہلے Remove EXIF data سے لوکیشن ہٹا دیں۔',
      'حالیہ نتائج History میں ملتے ہیں، اور وہیں سے دوبارہ چلا سکتے ہیں۔',
      'نیچے والا + بٹن حالیہ ٹولز اور کلپ بورڈ سے متن چسپاں کرتا ہے۔',
      'نتائج والی فائلیں Outputs میں رہتی ہیں؛ وہاں سے شیئر یا حذف کریں۔',
      'سیٹنگز میں زمرے اوپر نیچے کریں یا چھپا دیں — ہوم آپ کے مطابق ہوگا۔',
      'زیادہ تر ٹولز مکمل آف لائن چلتے ہیں؛ فائلیں فون سے باہر نہیں جاتیں۔',
    ],
    'ar' => const [
      'ضع نجمة على أي أداة لتظهر في المفضلة على الشاشة الرئيسية.',
      'قبل مشاركة صورة، أزل موقعها بأداة Remove EXIF data.',
      'نتائجك الأخيرة في السجل، ويمكنك إعادة تشغيلها من هناك.',
      'زر + في الأسفل يفتح الأدوات الأخيرة ويلصق النص من الحافظة.',
      'ملفات النتائج تعيش في المخرجات؛ شاركها أو احذفها من هناك.',
      'رتّب الفئات أو أخفِها من الإعدادات لتصبح الرئيسية كما تريد.',
      'معظم الأدوات تعمل دون اتصال تمامًا؛ ملفاتك لا تغادر الهاتف.',
    ],
    _ => const [
      'Star any tool and it appears under Favorites on Home.',
      'Before sharing a photo, strip its location with Remove EXIF data.',
      'Recent results live in History — tap one to run that tool again.',
      'The + button opens recent tools and pastes text from your clipboard.',
      'Result files live in Outputs; share or delete them from there.',
      'Reorder or hide categories in Settings to make Home yours.',
      'Most tools work fully offline; your files never leave the phone.',
    ],
  };

  // History
  String get historySubtitle => _pick(
    'Kept only on this phone. Delete anything, any time.',
    'صرف اس فون پر محفوظ۔ کچھ بھی، کبھی بھی حذف کریں۔',
    'محفوظ على هذا الهاتف فقط. احذف أي شيء في أي وقت.',
  );
  String get historyEmpty => _pick(
    'Nothing yet. Finished tools will appear here.',
    'ابھی کچھ نہیں۔ مکمل ٹولز یہاں نظر آئیں گے۔',
    'لا شيء بعد. ستظهر الأدوات المنتهية هنا.',
  );
  String get searchHistoryHint =>
      _pick('Search history', 'ہسٹری تلاش کریں', 'ابحث في السجل');
  String get scannedCodes =>
      _pick('Scanned codes', 'اسکین شدہ کوڈز', 'الرموز الممسوحة');
  String get clearScans =>
      _pick('Clear scans', 'اسکین صاف کریں', 'مسح عمليات المسح');
  String get clearHistoryTitle =>
      _pick('Clear all history?', 'ساری ہسٹری صاف کریں؟', 'مسح كل السجل؟');
  String get clearHistoryBody => _pick(
    'Tool history on this phone will be deleted.',
    'اس فون کی ٹول ہسٹری حذف ہو جائے گی۔',
    'سيُحذف سجل الأدوات على هذا الهاتف.',
  );
  String get deleteEntry =>
      _pick('Delete entry', 'اندراج حذف کریں', 'حذف الإدخال');
  String get copyScan => _pick('Copy scan', 'اسکین کاپی کریں', 'نسخ المسح');
  String get deleteScan => _pick('Delete scan', 'اسکین حذف کریں', 'حذف المسح');
  String get today => _pick('Today', 'آج', 'اليوم');
  String get noHistoryMatch => _pick(
    'No history matches your search or filter.',
    'آپ کی تلاش یا فلٹر سے کوئی ہسٹری نہیں ملی۔',
    'لا يوجد سجل يطابق بحثك أو عامل التصفية.',
  );

  // Settings
  String get theme => _pick('Theme', 'تھیم', 'المظهر');
  String get themeSubtitle => _pick(
    'System, light or dark ember glass',
    'سسٹم، ہلکی یا گہری ایمبَر گلاس',
    'النظام أو فاتح أو داكن',
  );
  String get themeSystem => _pick('System', 'سسٹم', 'النظام');
  String get themeLight => _pick('Light', 'ہلکی', 'فاتح');
  String get themeDark => _pick('Dark', 'گہری', 'داكن');
  String get language => _pick('Language', 'زبان', 'اللغة');
  String get languageSubtitle => _pick(
    'App screens in English, Urdu or Arabic. Tool names stay in English for now.',
    'ایپ کی اسکرینیں انگریزی، اردو یا عربی میں۔ ٹولز کے نام فی الحال انگریزی میں رہیں گے۔',
    'شاشات التطبيق بالإنجليزية أو الأردية أو العربية. تبقى أسماء الأدوات بالإنجليزية حاليًا.',
  );
  String get haptics => _pick('Haptic ticks', 'ہیپٹک ٹکس', 'اهتزاز اللمس');
  String get hapticsSubtitle => _pick(
    'Small vibration on taps',
    'ٹیپ پر ہلکی وائبریشن',
    'اهتزاز خفيف عند اللمس',
  );
  String get uiSounds => _pick('UI sounds', 'UI آوازیں', 'أصوات الواجهة');
  String get uiSoundsSubtitle => _pick(
    'Small click when switching tabs or opening tools',
    'ٹیب بدلنے یا ٹول کھولنے پر ہلکی کلک',
    'نقرة خفيفة عند تبديل التبويبات أو فتح الأدوات',
  );
  String get reduceMotion =>
      _pick('Reduce motion', 'حرکت کم کریں', 'تقليل الحركة');
  String get reduceMotionSubtitle =>
      _pick('Calmer animations', 'پُرسکون اینیمیشنز', 'رسوم متحركة أهدأ');
  String get outputs => _pick('Outputs', 'آؤٹ پٹس', 'المخرجات');
  String get outputsSubtitle => _pick(
    'Result files saved on this phone',
    'اس فون پر محفوظ نتائج کی فائلیں',
    'ملفات النتائج المحفوظة على هذا الهاتف',
  );
  String get packs => _pick('Extra packs', 'اضافی پیکس', 'الحزم الإضافية');
  String get packsSubtitle => _pick(
    'AI pack downloads from GitHub; Media and Archive are built in',
    'AI اور میڈیا پیکس جو آپ GitHub سے ڈاؤن لوڈ کر سکتے ہیں',
    'حزم الذكاء الاصطناعي والوسائط التي يمكنك تنزيلها من GitHub',
  );
  String get customizeHome =>
      _pick('Customize Home', 'ہوم اپنی مرضی کا بنائیں', 'تخصيص الرئيسية');
  String get customizeHomeSubtitle => _pick(
    'Reorder or hide categories',
    'زمرے اوپر نیچے کریں یا چھپائیں',
    'رتّب الفئات أو أخفِها',
  );
  String get privacyPolicy =>
      _pick('Privacy policy', 'پرائیویسی پالیسی', 'سياسة الخصوصية');
  String get privacyPolicySubtitle => _pick(
    'How your files and data are handled',
    'آپ کی فائلیں اور ڈیٹا کیسے سنبھالا جاتا ہے',
    'كيف تُعالج ملفاتك وبياناتك',
  );
  String get privacyOptions =>
      _pick('Privacy options', 'پرائیویسی آپشنز', 'خيارات الخصوصية');
  String get privacyOptionsSubtitle => _pick(
    'Ad consent choices',
    'اشتہار کی رضامندی کے انتخاب',
    'خيارات موافقة الإعلانات',
  );
  String get about =>
      _pick('About Vorinkit', 'Vorinkit کے بارے میں', 'حول Vorinkit');
  String get aboutSubtitle => _pick(
    'Version, tools and publisher',
    'ورژن، ٹولز اور ناشر',
    'الإصدار والأدوات والناشر',
  );
  String aboutBody(bool ads) => ads
      ? _pick(
          '431 tools work fully on your phone (2 AI tools need a future pack). Your files are never uploaded. Internet is used by ads and by extra-pack downloads from GitHub when you tap Download; speech tools may use your phone maker’s speech service.',
          '431 ٹولز مکمل طور پر آپ کے فون پر چلتے ہیں (2 AI ٹولز کے لیے مستقبل کا پیک چاہیے)۔ آپ کی فائلیں کبھی اپ لوڈ نہیں ہوتیں۔ انٹرنیٹ اشتہارات اور، جب آپ ڈاؤن لوڈ دبائیں، GitHub سے اضافی پیک ڈاؤن لوڈ استعمال کرتے ہیں؛ اسپیچ ٹولز فون بنانے والی کمپنی کی سروس استعمال کر سکتے ہیں۔',
          'تعمل 431 أداة بالكامل على هاتفك (أداتا ذكاء اصطناعي تحتاجان حزمة مستقبلية). لا تُرفع ملفاتك أبدًا. تستخدم الإعلانات الإنترنت، وكذلك تنزيل الحزم الإضافية من GitHub عندما تضغط تنزيل؛ وقد تستخدم أدوات الكلام خدمة صانع هاتفك.',
        )
      : _pick(
          '431 tools work fully on your phone (2 AI tools need a future pack). Your files are never uploaded. This version has no ads; internet is used only when you download an extra pack from GitHub, and speech tools may use your phone maker’s speech service.',
          '431 ٹولز مکمل طور پر آپ کے فون پر چلتے ہیں (2 AI ٹولز کے لیے مستقبل کا پیک چاہیے)۔ آپ کی فائلیں کبھی اپ لوڈ نہیں ہوتیں۔ اس ورژن میں اشتہارات نہیں؛ انٹرنیٹ صرف تب استعمال ہوتا ہے جب آپ GitHub سے اضافی پیک ڈاؤن لوڈ کریں، اور اسپیچ ٹولز فون بنانے والی کمپنی کی سروس استعمال کر سکتے ہیں۔',
          'تعمل 431 أداة بالكامل على هاتفك (أداتا ذكاء اصطناعي تحتاجان حزمة مستقبلية). لا تُرفع ملفاتك أبدًا. هذا الإصدار بلا إعلانات؛ يُستخدم الإنترنت فقط عندما تنزّل حزمة إضافية من GitHub، وقد تستخدم أدوات الكلام خدمة صانع هاتفك.',
        );
  String get licences => _pick(
    'Open-source licences',
    'اوپن سورس لائسنسز',
    'تراخيص المصادر المفتوحة',
  );

  // Customize home
  String get customizeNote => _pick(
    'Hidden categories disappear from Home and the Tools filter. Search still finds every tool.',
    'چھپے زمرے ہوم اور ٹولز فلٹر سے غائب ہو جاتے ہیں۔ تلاش پھر بھی ہر ٹول ڈھونڈ لیتی ہے۔',
    'تختفي الفئات المخفية من الرئيسية وعامل تصفية الأدوات. يبقى البحث يجد كل أداة.',
  );
  String get reset =>
      _pick('Reset to default', 'ڈیفالٹ پر واپس', 'إعادة التعيين');
  String moveUp(String c) =>
      _pick('Move $c up', '$c اوپر کریں', 'نقل $c لأعلى');
  String moveDown(String c) =>
      _pick('Move $c down', '$c نیچے کریں', 'نقل $c لأسفل');
  String showCategory(String c) => _pick('Show $c', '$c دکھائیں', 'إظهار $c');
  String hideCategory(String c) => _pick('Hide $c', '$c چھپائیں', 'إخفاء $c');

  // Outputs
  String get outputsEmpty => _pick(
    'No output files yet. Results you create will appear here.',
    'ابھی کوئی آؤٹ پٹ فائل نہیں۔ آپ کے بنائے نتائج یہاں نظر آئیں گے۔',
    'لا توجد ملفات مخرجات بعد. ستظهر نتائجك هنا.',
  );
  String get outputsNote => _pick(
    'Kept only on this phone. Outputs older than 7 days are deleted automatically — save or share anything you want to keep.',
    'صرف اس فون پر محفوظ۔ 7 دن سے پرانی آؤٹ پٹس خود حذف ہو جاتی ہیں — جو رکھنا ہے اسے محفوظ یا شیئر کر لیں۔',
    'محفوظة على هذا الهاتف فقط. تُحذف المخرجات الأقدم من 7 أيام تلقائيًا — احفظ أو شارك ما تريد الاحتفاظ به.',
  );
  String totalStorage(String size, int n) => _pick(
    '$n file${n == 1 ? '' : 's'} · $size total',
    '$n فائلیں · کل $size',
    '$n ملف · $size إجمالًا',
  );
  String get share => _pick('Share', 'شیئر کریں', 'مشاركة');
  String get openWith =>
      _pick('Open / share', 'کھولیں / شیئر کریں', 'فتح / مشاركة');
  String get saveCopy => _pick('Save a copy', 'کاپی محفوظ کریں', 'حفظ نسخة');
  String get refresh => _pick('Refresh', 'تازہ کریں', 'تحديث');
  String get clearAllOutputsTitle => _pick(
    'Delete all outputs?',
    'ساری آؤٹ پٹس حذف کریں؟',
    'حذف كل المخرجات؟',
  );
  String get clearAllOutputsBody => _pick(
    'Every result file in Outputs will be deleted from this phone. Copies you saved or shared elsewhere are untouched.',
    'آؤٹ پٹس کی ہر نتیجہ فائل اس فون سے حذف ہو جائے گی۔ جو کاپیاں آپ نے کہیں اور محفوظ یا شیئر کیں وہ محفوظ رہیں گی۔',
    'سيُحذف كل ملف نتائج في المخرجات من هذا الهاتف. النسخ التي حفظتها أو شاركتها في مكان آخر لن تتأثر.',
  );
  String deleteFileTitle(String name) =>
      _pick('Delete $name?', '$name حذف کریں؟', 'حذف $name؟');
  String get deleteFileBody => _pick(
    'This output file will be deleted from this phone.',
    'یہ آؤٹ پٹ فائل اس فون سے حذف ہو جائے گی۔',
    'سيُحذف ملف المخرجات هذا من هذا الهاتف.',
  );
  String get outputsLoadError => _pick(
    'Could not read the outputs folder.',
    'آؤٹ پٹس فولڈر نہیں پڑھا جا سکا۔',
    'تعذّرت قراءة مجلد المخرجات.',
  );

  // Packs
  String get packsTitle => packs;
  String get packsIntro => _pick(
    'Extra packs download from the official Vorinkit GitHub releases, only when you tap Download, and every download is checked against its SHA-256 hash. Media and Archive tools are already built in; only the AI pack is a future download.',
    'اضافی پیکس سرکاری Vorinkit GitHub ریلیزز سے صرف تب ڈاؤن لوڈ ہوتے ہیں جب آپ ڈاؤن لوڈ دبائیں، اور ہر ڈاؤن لوڈ اس کے SHA-256 ہیش سے جانچا جاتا ہے۔ پیک انسٹال کرنے سے اس کا ڈیٹا اس فون پر محفوظ ہوتا ہے — پیک انجن مستقبل کی ایپ اپڈیٹ میں آئیں گے، اس لیے پیک انسٹال ہونے پر بھی یہ ٹولز ابھی کام نہیں کرتے۔',
    'تُنزَّل الحزم الإضافية من إصدارات Vorinkit الرسمية على GitHub فقط عندما تضغط تنزيل، ويُتحقق من كل تنزيل ببصمة SHA-256. تثبيت الحزمة يحفظ بياناتها على هذا الهاتف — محركات الحزم تأتي في تحديث مستقبلي للتطبيق، لذا لا تعمل هذه الأدوات بعد حتى مع تثبيت الحزمة.',
  );
  String get notAvailableYet =>
      _pick('Not available yet', 'ابھی دستیاب نہیں', 'غير متاح بعد');
  String get sizeTbd =>
      _pick('Size TBD', 'سائز: ابھی طے ہونا ہے', 'الحجم: لم يُقرر بعد');
  String get notifyMe => _pick('Notify me', 'مجھے بتائیں', 'أعلمني');
  String get notifyMeSubtitle => _pick(
    'Saved on this phone only — no account, nothing is sent.',
    'صرف اس فون پر محفوظ — کوئی اکاؤنٹ نہیں، کچھ بھیجا نہیں جاتا۔',
    'يُحفظ على هذا الهاتف فقط — بلا حساب، ولا يُرسل شيء.',
  );
  String packToolsCount(int n) =>
      _pick(n == 1 ? '1 tool' : '$n tools', '$n ٹولز', '$n أداة');
  String get toolsUnlocked =>
      _pick('Tools it will unlock', 'جو ٹولز کھلیں گے', 'الأدوات التي ستفتحها');

  String get aiPackName => _pick('AI pack', 'AI پیک', 'حزمة الذكاء الاصطناعي');
  String get aiPackBlurb => _pick(
    'On-device AI models for background removal and real detail upscaling. Models run on the phone; photos are never uploaded.',
    'پس منظر ہٹانے اور اصل تفصیل بڑھانے کے لیے فون پر چلنے والے AI ماڈلز۔ ماڈلز فون پر چلتے ہیں؛ تصاویر کبھی اپ لوڈ نہیں ہوتیں۔',
    'نماذج ذكاء اصطناعي على الجهاز لإزالة الخلفية وتكبير التفاصيل الحقيقية. تعمل النماذج على الهاتف؛ لا تُرفع الصور أبدًا.',
  );
  String get mediaPackName => _pick('Media pack', 'میڈیا پیک', 'حزمة الوسائط');
  String get mediaPackBlurb => _pick(
    'Video and audio converting/editing is built in, using your phone\'s own codecs plus the LAME MP3 encoder. Nothing to download. A few formats depend on your phone (HEVC/WebM/AVI) and the app says so plainly.',
    'ویڈیو اور آڈیو بدلنا/ایڈٹ کرنا ایپ میں شامل ہے، فون کے اپنے کوڈیکس اور LAME MP3 انکوڈر کے ساتھ۔ کچھ ڈاؤن لوڈ نہیں کرنا۔ چند فارمیٹس فون پر منحصر ہیں (HEVC/WebM/AVI) اور ایپ صاف بتاتی ہے۔',
    'تحويل وتحرير الفيديو والصوت مضمّن في التطبيق باستخدام ترميزات هاتفك ومشفّر LAME MP3. لا شيء للتنزيل. بعض الصيغ تعتمد على الهاتف (HEVC/WebM/AVI) ويخبرك التطبيق بوضوح.',
  );
  String get archivePackName =>
      _pick('Archive pack', 'آرکائیو پیک', 'حزمة الأرشيف');
  String get archivePackBlurb => _pick(
    '7z extraction is being built into the app itself, so there is nothing to download for it. ZIP, TAR and GZIP extraction work now.',
    '7z کھولنا ایپ کے اندر ہی بنایا جا رہا ہے، اس لیے اس کے لیے کچھ ڈاؤن لوڈ نہیں کرنا۔ ZIP، TAR اور GZIP کھولنا ابھی کام کرتا ہے۔',
    'يُبنى استخراج 7z داخل التطبيق نفسه، فلا شيء لتنزيله له. استخراج ZIP وTAR وGZIP يعمل الآن.',
  );
  String get includedInApp =>
      _pick('Included in app', 'ایپ میں شامل', 'مضمّن في التطبيق');
  String get packNotPublished =>
      _pick('Not published yet', 'ابھی شائع نہیں ہوا', 'لم يُنشر بعد');
  String get packNotPublishedNote => _pick(
    'This pack is not on GitHub yet, so there is nothing to download today. No size is promised until it is published.',
    'یہ پیک ابھی GitHub پر نہیں، اس لیے آج ڈاؤن لوڈ کرنے کو کچھ نہیں۔ شائع ہونے تک کوئی سائز وعدہ نہیں۔',
    'هذه الحزمة ليست على GitHub بعد، فلا شيء لتنزيله اليوم. لا يُوعد بأي حجم حتى تُنشر.',
  );
  String get packAvailable => _pick('Available', 'دستیاب', 'متاح');
  String get packInstalled => _pick('Installed', 'انسٹال شدہ', 'مثبّت');
  String get packUpdateAvailable =>
      _pick('Update available', 'اپڈیٹ دستیاب', 'يوجد تحديث');
  String get downloadPack => _pick('Download', 'ڈاؤن لوڈ کریں', 'تنزيل');
  String get updatePack => _pick('Update', 'اپڈیٹ کریں', 'تحديث');
  String get importPack =>
      _pick('Import pack file', 'پیک فائل درآمد کریں', 'استيراد ملف حزمة');
  String get importPackNote => _pick(
    'Already downloaded a pack zip? Import it from your files instead.',
    'پیک zip پہلے سے ڈاؤن لوڈ ہے؟ اسے اپنی فائلوں سے درآمد کریں۔',
    'نزّلت ملف zip للحزمة من قبل؟ استورده من ملفاتك بدلًا من ذلك.',
  );
  String get cancelDownload =>
      _pick('Cancel download', 'ڈاؤن لوڈ منسوخ کریں', 'إلغاء التنزيل');
  String downloadingPercent(int percent) => _pick(
    'Downloading… $percent%',
    'ڈاؤن لوڈ ہو رہا ہے… $percent٪',
    'جارٍ التنزيل… $percent٪',
  );
  String get installingPack =>
      _pick('Installing…', 'انسٹال ہو رہا ہے…', 'جارٍ التثبيت…');
  String get checkingPacks => _pick(
    'Checking GitHub for packs…',
    'GitHub پر پیکس دیکھے جا رہے ہیں…',
    'جارٍ التحقق من الحزم على GitHub…',
  );
  String get checkAgain => _pick('Check again', 'دوبارہ دیکھیں', 'تحقق مجددًا');
  String packVersionLabel(String v) =>
      _pick('Version $v', 'ورژن $v', 'الإصدار $v');
  String packInstalledLabel(String v, String size) => _pick(
    'Installed · version $v · $size on this phone',
    'انسٹال شدہ · ورژن $v · اس فون پر $size',
    'مثبّت · الإصدار $v · $size على هذا الهاتف',
  );
  String packUpdateLabel(String installed, String available) => _pick(
    'Version $available is available (you have $installed).',
    'ورژن $available دستیاب ہے (آپ کے پاس $installed ہے)۔',
    'الإصدار $available متاح (لديك $installed).',
  );
  String packNeedsNewerApp(String v) => _pick(
    'Needs Vorinkit $v or newer — update the app first.',
    'Vorinkit $v یا نیا چاہیے — پہلے ایپ اپڈیٹ کریں۔',
    'يحتاج Vorinkit $v أو أحدث — حدّث التطبيق أولًا.',
  );
  String get packEnginesComing => _pick(
    'Pack data is saved on this phone. The tools unlock when the pack engine arrives in a future app update — they do not work yet.',
    'پیک ڈیٹا اس فون پر محفوظ ہے۔ ٹولز تب کھلیں گے جب پیک انجن مستقبل کی ایپ اپڈیٹ میں آئے گا — وہ ابھی کام نہیں کرتے۔',
    'بيانات الحزمة محفوظة على هذا الهاتف. تُفتح الأدوات عندما يصل محرك الحزمة في تحديث مستقبلي — لا تعمل بعد.',
  );
  String deletePackTitle(String name) =>
      _pick('Delete $name?', '$name حذف کریں؟', 'حذف $name؟');
  String get deletePackBody => _pick(
    'The downloaded pack data will be deleted from this phone. You can download it again later.',
    'ڈاؤن لوڈ شدہ پیک ڈیٹا اس فون سے حذف ہو جائے گا۔ آپ اسے بعد میں دوبارہ ڈاؤن لوڈ کر سکتے ہیں۔',
    'ستُحذف بيانات الحزمة المنزّلة من هذا الهاتف. يمكنك تنزيلها مجددًا لاحقًا.',
  );
  String packDeleted(String name) =>
      _pick('$name deleted.', '$name حذف ہو گیا۔', 'حُذف $name.');
  String packInstalledDone(String name) => _pick(
    '$name data installed. Its tools unlock in a future app update.',
    '$name کا ڈیٹا انسٹال ہو گیا۔ اس کے ٹولز مستقبل کی ایپ اپڈیٹ میں کھلیں گے۔',
    'ثُبّتت بيانات $name. تُفتح أدواتها في تحديث مستقبلي للتطبيق.',
  );
  String get unverifiedPackTitle => _pick(
    'Unverified pack file',
    'غیر تصدیق شدہ پیک فائل',
    'ملف حزمة غير موثّق',
  );
  String unverifiedPackBody(String name, String version) => _pick(
    'Vorinkit has no known SHA-256 for $name $version, so this file\'s source cannot be verified. Only import packs you downloaded from the official Vorinkit GitHub releases.',
    'Vorinkit کے پاس $name $version کا معلوم SHA-256 نہیں، اس لیے اس فائل کا ماخذ تصدیق نہیں ہو سکتا۔ صرف وہ پیکس درآمد کریں جو آپ نے سرکاری Vorinkit GitHub ریلیزز سے ڈاؤن لوڈ کیے ہوں۔',
    'لا توجد لدى Vorinkit بصمة SHA-256 معروفة لـ $name $version، فلا يمكن التحقق من مصدر هذا الملف. استورد فقط الحزم التي نزّلتها من إصدارات Vorinkit الرسمية على GitHub.',
  );
  String get importAnyway =>
      _pick('Import anyway', 'پھر بھی درآمد کریں', 'استيراد على أي حال');
  String get packErrorNotPublished => _pick(
    'Packs are not published on GitHub yet, so there is nothing to download today.',
    'پیکس ابھی GitHub پر شائع نہیں ہوئے، اس لیے آج ڈاؤن لوڈ کرنے کو کچھ نہیں۔',
    'الحزم لم تُنشر على GitHub بعد، فلا شيء لتنزيله اليوم.',
  );
  String get packErrorNetwork => _pick(
    'Could not reach GitHub. Check your internet connection and try again.',
    'GitHub تک رسائی نہیں ہوئی۔ اپنا انٹرنیٹ دیکھیں اور دوبارہ کوشش کریں۔',
    'تعذّر الوصول إلى GitHub. تحقق من اتصالك بالإنترنت وحاول مجددًا.',
  );
  String packErrorHttp(int code) => _pick(
    'GitHub returned HTTP $code. Try again later.',
    'GitHub نے HTTP $code دیا۔ بعد میں دوبارہ کوشش کریں۔',
    'أعاد GitHub الخطأ HTTP $code. حاول لاحقًا.',
  );
  String get packErrorInvalidManifest => _pick(
    'The pack list from GitHub could not be read, so nothing was downloaded.',
    'GitHub سے پیک فہرست پڑھی نہیں جا سکی، اس لیے کچھ ڈاؤن لوڈ نہیں ہوا۔',
    'تعذّرت قراءة قائمة الحزم من GitHub، فلم يُنزَّل شيء.',
  );
  String get packErrorHashMismatch => _pick(
    'The file failed its SHA-256 check, so it was not installed. It may be damaged or changed.',
    'فائل SHA-256 جانچ میں ناکام رہی، اس لیے انسٹال نہیں ہوئی۔ یہ خراب یا بدلی ہوئی ہو سکتی ہے۔',
    'فشل الملف في فحص SHA-256، فلم يُثبَّت. قد يكون تالفًا أو معدّلًا.',
  );
  String get packErrorInvalidPack => _pick(
    'That file is not a valid Vorinkit pack, so it was not installed.',
    'وہ فائل درست Vorinkit پیک نہیں، اس لیے انسٹال نہیں ہوئی۔',
    'ذلك الملف ليس حزمة Vorinkit صالحة، فلم يُثبَّت.',
  );
  String get packErrorZipSlip => _pick(
    'That pack contains unsafe file paths, so it was not installed.',
    'اس پیک میں غیر محفوظ فائل راستے ہیں، اس لیے انسٹال نہیں ہوا۔',
    'تحتوي تلك الحزمة على مسارات ملفات غير آمنة، فلم تُثبَّت.',
  );
  String get packErrorCancelled => _pick(
    'Download cancelled. Nothing was installed.',
    'ڈاؤن لوڈ منسوخ ہو گیا۔ کچھ انسٹال نہیں ہوا۔',
    'أُلغي التنزيل. لم يُثبَّت شيء.',
  );
  String get packErrorIo => _pick(
    'Something went wrong saving the pack on this phone. Check free storage and try again.',
    'اس فون پر پیک محفوظ کرنے میں مسئلہ ہوا۔ خالی جگہ دیکھیں اور دوبارہ کوشش کریں۔',
    'حدث خطأ أثناء حفظ الحزمة على هذا الهاتف. تحقق من المساحة الحرة وحاول مجددًا.',
  );

  // Share chooser
  String get shareTitle =>
      _pick('Open with a tool', 'کسی ٹول سے کھولیں', 'افتح بأداة');
  String get shareSubtitle => _pick(
    'Pick what to do with what you shared. It stays on your phone.',
    'منتخب کریں شیئر کی گئی چیز کے ساتھ کیا کرنا ہے۔ یہ آپ کے فون پر ہی رہتی ہے۔',
    'اختر ما تفعله بما شاركته. يبقى على هاتفك.',
  );
  String fileReady(String name) => _pick(
    'File ready: $name — pick it in the tool',
    'فائل تیار ہے: $name — ٹول میں اسے منتخب کریں',
    'الملف جاهز: $name — اختره في الأداة',
  );

  // Onboarding / splash
  String get splashTagline => _pick(
    '431 tools. On your phone.',
    '431 ٹولز۔ آپ کے فون پر۔',
    '431 أداة. على هاتفك.',
  );

  /// (title, body) per onboarding page.
  List<(String, String)> onboardingPages(bool ads) => [
    (
      _pick('431 tools, one app', '431 ٹولز، ایک ایپ', '431 أداة، تطبيق واحد'),
      _pick(
        'PDF, image, audio, QR, OCR, security, converters and more — everything runs on your phone, nothing is uploaded.',
        'PDF، تصویر، آڈیو، QR، OCR، سیکیورٹی، کنورٹرز اور بہت کچھ — سب آپ کے فون پر چلتا ہے، کچھ اپ لوڈ نہیں ہوتا۔',
        'PDF وصور وصوت وQR وOCR وأمان ومحوّلات والمزيد — كل شيء يعمل على هاتفك، ولا يُرفع شيء.',
      ),
    ),
    (
      _pick('Private by design', 'ڈیزائن سے نجی', 'خاص بالتصميم'),
      ads
          ? _pick(
              'Your files never leave the phone. Internet is used by small banner ads and by extra-pack downloads from GitHub when you tap Download — and the speech tools use your phone maker\'s speech service.',
              'آپ کی فائلیں فون سے باہر نہیں جاتیں۔ انٹرنیٹ چھوٹے بینر اشتہارات اور، جب آپ ڈاؤن لوڈ دبائیں، GitHub سے اضافی پیک ڈاؤن لوڈ استعمال کرتے ہیں — اور اسپیچ ٹولز فون بنانے والی کمپنی کی سروس استعمال کرتے ہیں۔',
              'ملفاتك لا تغادر الهاتف أبدًا. تستخدم إعلانات البانر الصغيرة الإنترنت، وكذلك تنزيل الحزم الإضافية من GitHub عندما تضغط تنزيل — وتستخدم أدوات الكلام خدمة صانع هاتفك.',
            )
          : _pick(
              'This version has no ads. Internet is used only when you download an extra pack from GitHub, and the speech tools can use your phone maker\'s speech service.',
              'اس ورژن میں اشتہارات نہیں۔ انٹرنیٹ صرف تب استعمال ہوتا ہے جب آپ GitHub سے اضافی پیک ڈاؤن لوڈ کریں، اور اسپیچ ٹولز فون بنانے والی کمپنی کی سروس استعمال کر سکتے ہیں۔',
              'هذا الإصدار بلا إعلانات. يُستخدم الإنترنت فقط عندما تنزّل حزمة إضافية من GitHub، وقد تستخدم أدوات الكلام خدمة صانع هاتفك.',
            ),
    ),
    (
      _pick(
        'Made for daily use',
        'روزانہ استعمال کے لیے',
        'مصمم للاستخدام اليومي',
      ),
      _pick(
        'Star your favorites, pick up from recents and history, and share or save every result. 39 extra tools need a future pack and say so honestly.',
        'پسندیدہ پر ستارہ لگائیں، حالیہ اور ہسٹری سے جاری رکھیں، اور ہر نتیجہ شیئر یا محفوظ کریں۔ 39 اضافی ٹولز کے لیے مستقبل کا پیک چاہیے اور وہ ایمانداری سے بتاتے ہیں۔',
        'ضع نجمة على المفضلة، وتابع من الأخيرة والسجل، وشارك أو احفظ كل نتيجة. 39 أداة إضافية تحتاج حزمة مستقبلية وتقول ذلك بصدق.',
      ),
    ),
  ];
}
