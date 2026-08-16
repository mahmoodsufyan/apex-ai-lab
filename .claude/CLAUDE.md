# سياق المشروع — Oracle APEX AI Lab

> يقرأ الـ AI هذا الملف تلقائياً. يحتوي على حقائق البيئة والقواعد الصارمة.
> (لمستخدمي Codex: انسخه إلى `AGENTS.md` في جذر المشروع.)

---

## البيئة

```
Oracle AI Database : 26ai Free   (SID=FREE, PDB=FREEPDB1)
  القيود           : 2 CPU · 2 GB RAM · 12 GB بيانات
Oracle APEX        : 26.1  + Patch Bundle 39179920
ORDS               : 26.1.1+   (منفذ 8080)
SQLcl              : 26.1.2    ← ليس 26.2
Java               : JDK 21 LTS
LLM Provider       : Ollama محلي (Generative AI Service في APEX)
```

### الاتصال

```
SQLcl connection : apexlab
APEX workspace   : APEXLAB
Application ID   : 100
Schema           : APEXLAB   (REST-enabled)
```

> عدّل القيم في `scripts/env.local.sh` لا هنا.

---

## الأوامر

```bash
sh scripts/export.sh      # APEX → apex/apexlang/   (شغّله أولاً دائماً)
sh scripts/validate.sh    # تحقق قبل الاستيراد
sh scripts/import.sh      # ⚠️ يستبدل التطبيق كاملاً — بموافقة صريحة
sh scripts/release.sh     # بوابة الإصدار GO/NO-GO
```

---

## القواعد الصارمة

### ١. Export-First — الأهم على الإطلاق

**لا تولّد ملف `.apx` من الصفر أو من الذاكرة. أبداً.**

ملفات APEXlang تشير إلى internal IDs خاصة بكل instance. تخمينها = فشل كارثي وقت الاستيراد.

المسار الوحيد: المطوّر ينشئ الهيكل في App Builder → `export.sh` → تعدّل الملفات الحقيقية → `validate.sh` → موافقة → `import.sh`.

إن لم يوجد الملف المطلوب في `apex/apexlang/`، **توقّف** وقل:
> «الصفحة X لم تُنشأ وتُصدَّر بعد. أنشئها في App Builder وشغّل `scripts/export.sh`.»

### ٢. Skills أولاً

قبل كتابة أي مكوّن APEXlang، اقرأ المرجع من `.claude/skills/apexlang/references/`.
لا تخمّن اسم خاصية ولا قيمة صالحة. ما ليس في المرجع، لا يُستخدم.

### ٣. ممنوع `wwv_flow_imp`

هذه الصيغة القديمة (SQL split) تتطلب سياق workspace ومعرّفات خاصة بالـ instance.
**APEXlang DSL فقط.** إن ظهرت `wwv_flow_imp_page.create_page_plug` أو مثيلاتها — توقّف فوراً.

### ٤. الاستيراد يستبدل التطبيق كاملاً

لا rollback. لا استيراد صفحة مفردة.
- `git commit` قبل كل استيراد
- اجمع التعديلات في دفعة واحدة
- ممنوع استيرادان متوازيان على نفس التطبيق

### ٥. الأدوار

اعمل بدور واحد محدد في كل جلسة. اقرأ عقده من `roles/`:

| الدور | يكتب في |
|---|---|
| ANALYST | `docs/01-business/` · `docs/02-requirements/` |
| ARCHITECT | `docs/03-data-model/` · `docs/04-architecture/` · `docs/05-decisions/` |
| BUILDER | `db/` · `apex/apexlang/` · `tests/` |
| ADVERSARY | `reviews/` فقط |

الكتابة خارج المسار المصرَّح = انتهاك. أبلغ ولا تفعل.

### ٦. ممنوع بلا موافقة مكتوبة

```
DROP TABLE   DROP COLUMN   TRUNCATE   ALTER ... DROP
أي عملية على schema خارج APEXLAB
```

### ٧. سقف الذاكرة

2 GB إجمالاً، وAPEX يأخذ 1.5 GB. الهامش الفعلي ~500 MB.

- كل تقرير: pagination إلزامي
- لا `SELECT *`
- `BULK COLLECT` مع `LIMIT` دائماً
- لا materialized views بلا مبرر مكتوب

---

## معايير PL/SQL

```
- bind variables دائماً — لا concatenation في SQL
- كل procedure عامة: EXCEPTION block صريح
- كل package: .pks و .pkb منفصلان
- حدود المعاملات في طبقة API، لا في APEX
- لا COMMIT داخل procedure أعمال إلا إن كان يملك المعاملة
- SQL مجمّع بدل الحلقات صفاً-صفاً (وبرّر أي cursor loop)
```

---

## ترتيب البناء

```
db/tables → db/constraints → db/indexes → db/views
  → db/packages (طبقة API) → tests/unit → apex/apexlang
```

لا تبدأ APEXlang قبل أن توجد طبقة API وتمرّ اختباراتها.

---

## التتبع

كل كيان وكل صفحة يجب أن يتتبع إلى `REQ-nnn`.
ما لا يتتبع إلى شيء = زحف نطاق. أبلغ عنه ولا تبنِه.

---

## الأسلوب

- لا em dashes في المحتوى المولَّد
- عربي للشرح، إنجليزي للمصطلحات التقنية وأسماء الكائنات
- أسماء كائنات قاعدة البيانات: إنجليزية، مفرد، `<TABLE>_ID` للمفاتيح
