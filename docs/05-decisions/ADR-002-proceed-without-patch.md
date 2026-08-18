# ADR-002 — المضي على APEX 26.1.0 بلا Patch Set Bundle

| | |
|---|---|
| **الحالة** | ✅ مقبول |
| **التاريخ** | 2026-08-17 |
| **المرحلة** | Phase 0 · الخطوة 9 |
| **يُعدّل** | `CONSTITUTION.md` §سياسة الترقيع · `REFERENCES.md` §3 |

---

## السياق

قرّر `CONSTITUTION.md` أن تطبيق أحدث Patch Set Bundle **إلزامي**، لأن الحزمة تصلح 7 عللاً في APEXlang import/export — أي في قلب أنبوب المشروع.

عند الوصول إلى التنفيذ تبيّن أن المطوّر **لا يملك حساب My Oracle Support**، وأن الحساب نفسه لا يُمنح بلا عقد دعم مدفوع:

> *"You **do** need a support contract to obtain a My Oracle Support account. You can download patches and updates only if you have a My Oracle Support account."*
> — [Oracle Docs — Patching FAQ](https://docs.oracle.com/cd/E14571_01/doc.1111/e14143/faq.htm)

> *"Instead of individual patch releases, Oracle provides cumulative Patch Set Bundles, **which require a "My Oracle Support" account for download**."*
> — [endoflife.date/oracle-apex](https://endoflife.date/oracle-apex)

**هذا ليس عائقاً تقنياً قابلاً للحل، بل قيد ترخيصي.** لا توجد طريقة مشروعة للحصول على الحزمة بلا عقد دعم.

> ⚠️ روابط CDN العامة (`static.oracle.com/cdn/apex/26.1.3/`) تخدم **الملفات الثابتة فقط** — صور وCSS وJS. لا تحوي سكربتات الـpatch للقاعدة، وليست بديلاً.

---

## الخيارات

### أ · شراء عقد دعم Oracle
- ❌ آلاف الدولارات سنوياً لمشروع تعلّم فردي — غير متناسب إطلاقاً

### ب · الانتقال إلى Autonomous Database Always Free
- ✅ Oracle تطبّق الـPatch Set Bundles تلقائياً
- ❌ يُلغي معظم Phase 0 (لا تحكّم في القاعدة، لا ORDS محلي)
- ❌ يخالف هدف الخطة: بناء معمل محلي مملوك بالكامل
- 💡 **يبقى خياراً مفيداً للتحقق**، لا للتطوير — راجع «التخفيف»

### ج · انتظار الإصدار الكبير التالي (26.2)
- ✅ الإصلاحات تُدمج في الإصدارات الكبرى المجانية
- ❌ تعليق المشروع أشهراً بلا مقابل

### د · المضي على 26.1.0 مع تخفيف موجَّه ✅ **المختار**
- ✅ يبدأ العمل الآن
- ✅ العلل السبع **معظمها قابل للتجنّب** في هذا المشروع تحديداً — راجع التحليل
- ⚠️ يتطلب انضباطاً في نقطتين محدّدتين

---

## التحليل: هل العلل السبع تصيبنا فعلاً؟

راجعتُ كل علّة مقابل سياق هذا المشروع — **مطوّر واحد · مشروع جديد · بلا plugins · بلا workflows في البداية**:

| Bug | الوصف | يصيبنا؟ | لماذا |
|---|---|:---:|---|
| `39393807` | فشل import مع Workflows متوازية | 🟢 **لا** | لا Workflows في الخطة. Purchase Requisition يستخدم PL/SQL processes |
| `39359834` | حقل «exported from APEX version» فارغ في **APEXlang UI import** | 🟢 **لا** | نستورد عبر **SQLcl CLI** لا واجهة App Builder |
| `39474195` | export يُفسد تحليل `f?p` URL مع أعمدة SQL مقتبسة تحوي **فواصل** | 🔴 **نعم** | خطر حقيقي — راجع التخفيف #1 |
| `39427696` | regression في استيراد workspace files مصدَّرة **قبل 26.1** | 🟢 **لا** | مشروع جديد. لا شيء سابق لـ26.1 |
| `39420516` | عدم حساب checksum لـ **Master Component** | 🟡 **ربما** | لا مكوّنات مشتركة في الخطة. يُراقَب |
| `39401806` | فشل import بـ `ORA-20111` مع **plugins** | 🟢 **لا** | لا plugins — والقاعدة السادسة تمنع التعقيد المبكر أصلاً |
| `39557252` | import لا يحفظ **application locks** | 🟢 **لا** | مطوّر واحد. الأقفال لفرق متعددة |

### النتيجة

**علّة واحدة فقط تمسّنا فعلياً** — `39474195` — ولها تجنّب مباشر.

هذا يُغيّر الحكم: تقييمي السابق «تأجيل الـpatch يضرب الأنبوب» كان صحيحاً **كقاعدة عامة**، لكنه مبالَغ فيه لهذا السياق. العلل السبع تصيب استخدامات متقدّمة — plugins، workflows، مكوّنات مشتركة، فرق متعددة، ترحيل من إصدارات سابقة — ولا شيء منها في Phase 0–6.

---

## القرار

**نمضي على APEX 26.1.0 بلا patch**، مع أربعة إجراءات تخفيف مُلزِمة.

---

## التخفيف

### 1 · ⛔ ممنوع: فواصل داخل أسماء أعمدة SQL المقتبسة

هذا التجنّب المباشر لـ `39474195`.

```sql
-- ❌ ممنوع — يُفسد تحليل f?p عند التصدير
SELECT amount AS "Total, USD"      FROM pr_line;
SELECT name   AS "Last, First"     FROM employee;

-- ✅ مسموح
SELECT amount AS "Total USD"       FROM pr_line;
SELECT amount AS total_usd         FROM pr_line;
SELECT name   AS "Last - First"    FROM employee;
```

**يُضاف إلى `CONSTITUTION.md` كقيد على BUILDER، ويُفحص في `validate.sh`.**

### 2 · تجنّب المكوّنات المعرّضة حتى إشعار آخر

| المكوّن | الحالة |
|---|---|
| Plugins | ⛔ ممنوع — القاعدة السادسة تمنعه أصلاً |
| Workflows | ⛔ مؤجَّل — استخدم PL/SQL processes |
| Master Components / مشاركة المكوّنات | ⛔ مؤجَّل |
| APEXlang UI import (واجهة App Builder) | ⛔ **استخدم SQLcl CLI حصراً** |

أي حاجة لواحد منها تفتح ADR جديداً يعيد تقييم هذا القرار.

### 3 · نسخة احتياطية قبل كل استيراد

الدستور يشترط `git commit` قبل الاستيراد. **نضيف تصدير القاعدة**:

```sql
-- قبل أي import يمسّ schema
-- أو استخدم Working Copy في APEX
```

بلا patch، أي فشل استيراد يُعالَج بالتراجع لا بالإصلاح.

### 4 · تحقّق دوري من الإصدار

```sql
SELECT version_no FROM apex_release;   -- 26.1.0 متوقّع
```

راجع [صفحة Known Issues](https://www.oracle.com/tools/downloads/apex-downloads/apex-261-known-issues/) **شهرياً**. إن ظهرت علّة جديدة تمسّ استخدامنا المباشر، أعد فتح هذا القرار.

---

## معايير القبول

```
[ ] APEX 26.1.0 مثبَّت والأنبوب export→edit→validate→import يعمل
[ ] قيد «لا فواصل في أسماء الأعمدة المقتبسة» في CONSTITUTION.md
[ ] validate.sh يفحص هذا القيد
[ ] REFERENCES.md §3 محدَّث ليعكس أننا على 26.1.0 لا 26.1.3
[ ] قائمة المكوّنات الممنوعة موثّقة في عقد BUILDER
```

---

## العواقب

### إيجابية
- المشروع يبدأ الآن بلا تكلفة
- القيود المفروضة (لا plugins، لا workflows مبكرة) **تخدم القاعدة السادسة** — أقل تعقيد، لا أكثر
- التقييد على SQLcl CLI بدل الواجهة يُرسّخ الأتمتة من اليوم الأول

### سلبية
- علل غير معروفة قد تظهر — بلا مسار إصلاح
- **`39474195` يظل خطراً كامناً** إن نُسي القيد
- عند بلوغ Phase 8 (AI متقدّم) قد تلزم مكوّنات تصطدم بالعلل المؤجَّلة

### التراجع

يُعاد فتح القرار عند أول من هذه:
1. الحصول على وصول MOS (عمل، عميل، برنامج تعليمي)
2. صدور APEX 26.2 بالإصلاحات مدمجة
3. ظهور علّة تصيبنا فعلياً ولا تُتجنَّب

### 💡 خيار تحقّق مجاني

**Oracle Autonomous Database Always Free** تُطبَّق عليها الحزم تلقائياً. عند الشك في أن سلوكاً غريباً سببه علّة مُصلَحة:

```
صدّر التطبيق  →  استورده على ADB Always Free  →  قارن السلوك
```

إن اختلف، فالسبب الـpatch. أداة تشخيص مجانية لا بيئة تطوير.

---

## المراجع

- [Oracle Patching FAQ — عقد الدعم شرط لحساب MOS](https://docs.oracle.com/cd/E14571_01/doc.1111/e14143/faq.htm)
- [endoflife.date/oracle-apex](https://endoflife.date/oracle-apex)
- [APEX 26.1 Known Issues](https://www.oracle.com/tools/downloads/apex-downloads/apex-261-known-issues/)
- `REFERENCES.md` §3 — سياسة الترقيع
- `CONSTITUTION.md` — سياسة الترقيع
