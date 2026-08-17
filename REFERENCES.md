# REFERENCES — المراجع والإصدارات المثبَّتة

> **هذا هو الموضع الوحيد الذي تُذكر فيه أرقام الإصدارات.**
> الدستور يحمل القواعد، وهذا الملف يحمل الأرقام. الأرقام تتقادم — القواعد لا.
>
> عند أي ترقية: حدّث هنا، وسجّل السبب في `docs/05-decisions/` كـ ADR.

آخر مراجعة: **2026-08-17**

---

## 1. Reference Stack

| المكوّن | الإصدار المعتمَد | ملاحظة |
|---|---|---|
| نظام التشغيل | Windows 11 Pro x64 | — |
| قاعدة البيانات | Oracle AI Database 26ai Free | SID=`FREE` · PDB=`FREEPDB1` |
| الحد الأدنى لنسخة القاعدة | **23.26.0** (أكتوبر 2025) | متطلب APEX 26.1 على 26ai |
| APEX | **26.1** + أحدث Patch Set Bundle | راجع §3 |
| ORDS | **26.1.1+** | يُثبَّت **قبل** APEX — راجع §4 |
| Java | **JDK 21 LTS** | Oracle توثّق دعم 17 و21؛ نختار 21 كـLTS baseline |
| SQLcl | **26.1.2** | ⛔ **لا 26.2** — راجع §5 |
| صيغة التصدير | APEXlang (`-exptype apexlang`) | — |
| مكتبة المهارات | `oracle/skills` | `npx skills add` |
| LLM محلي | Ollama | — |
| المحرّر | VS Code + Oracle SQL Developer extension | — |
| التحكم بالإصدار | Git + GitHub | — |
| الاختبارات | utPLSQL | — |
| CI/CD | GitHub Actions | — |
| AI متقدّم | OCI · Vector · RAG · Select AI · MCP | **Phase 8 فقط** — راجع §6 |

---

## 2. متطلبات التثبيت الرسمية

المصدر: [APEX 26.1 Installation Guide — Installation Requirements](https://docs.oracle.com/en/database/oracle/apex/26.1/htmig/apex-installation-requirements.html)

### 2.1 الذاكرة — §2.1.1

> *"Oracle APEX requires the system global area (SGA) to be at least 1200 MB and program global area (PGA) to be at least 300 MB."*

```sql
SHOW PARAMETER SGA_TARGET
SHOW PARAMETER PGA_AGGREGATE_TARGET

ALTER SYSTEM SET SGA_TARGET='1200M'          SCOPE=spfile;
ALTER SYSTEM SET PGA_AGGREGATE_TARGET='300M' SCOPE=spfile;

SHUTDOWN
STARTUP
-- ثم أعد التحقق
```

> إن كان `SGA_TARGET = 0` فالقاعدة تستخدم Automatic Memory Management — اضبط `MEMORY_TARGET` بدلاً منها.

**الأثر على 26ai Free:** 1500 MB من أصل 2048 MB = **73٪**. المتبقي ~548 MB. هذا قيد تصميمي دائم.

### 2.2 WORKAREA_SIZE_POLICY — §2.1.2

```sql
SHOW PARAMETER WORKAREA_SIZE_POLICY

-- إن كانت MANUAL:
ALTER SESSION SET WORKAREA_SIZE_POLICY = AUTO;
-- ثم نفّذ التثبيت في نفس الجلسة

-- في CDB يجب أن تكون على مستوى النظام:
ALTER SYSTEM SET WORKAREA_SIZE_POLICY=AUTO SCOPE=BOTH;
```

### 2.3 مساحة القرص — §2.4

| البند | المساحة |
|---|---|
| ملفات APEX (إنجليزي فقط، `apex_26.1_en.zip`) | 670 MB |
| ملفات APEX (كامل، `apex_26.1.zip`) | 1178 MB |
| APEX tablespace | 260 MB |
| `SYSTEM` tablespace | 128 MB |
| كل لغة إضافية | 60 MB |

### 2.4 Oracle XML DB — §2.5

إلزامي. **المثبِّت يتوقف بدونه.** وتثبيته يُنشئ مستخدم `ANONYMOUS` — **لا يجوز حذفه**، وإلا تعطّل workspace provisioning.

---

## 3. الترقيع (Patching)

| | |
|---|---|
| رقم الحزمة التراكمية | **39179920** (My Oracle Support) |
| آخر تحديث معروف | **10 أغسطس 2026** |
| `PATCH_VERSION` وقت كتابة هذا | **3** → نسخة المنتج **26.1.3** |
| الطبيعة | تراكمية · تُحدَّث مراراً · **تُعاد إعادة تطبيقها** |

```sql
SELECT version_no FROM apex_release;   -- المتوقع: 26.1.3 أو أحدث
```

### لماذا هذه الحزمة إلزامية

تصلح عللاً في **APEXlang import/export تحديداً** — أي في قلب الأنبوب الذي يقوم عليه المشروع:

| Bug | الأثر |
|---|---|
| `39393807` | فشل import مع Workflows متوازية |
| `39359834` | حقل «exported from APEX version» فارغ في APEXlang UI import |
| `39474195` | export يُفسد تحليل `f?p` URL مع أعمدة SQL مقتبسة تحوي فواصل |
| `39427696` | regression في استيراد workspace files المصدَّرة قبل 26.1 |
| `39420516` | عدم حساب checksum لـ Master Component |
| `39401806` | فشل import بـ `ORA-20111` مع plugins |
| `39557252` | import لا يحفظ application locks |

Release Notes 26.1 تخصّص القسم **10.1** لـ *Known Issues for Importing APEXlang Applications in App Builder*.

**تنبيه:** APEX 26.1 صدر 14 مايو 2026 وأُعيد إصداره **25 مايو** لمعالجة bug 39397271. تأكد أنك على النسخة المعاد إصدارها.

🔗 [صفحة Known Issues لـ 26.1](https://www.oracle.com/tools/downloads/apex-downloads/apex-261-known-issues/) — **راجعها دورياً.**

---

## 4. ترتيب التثبيت

**تغيّر في 26.1.** من دليل التثبيت §2.3:

> *"As of Oracle APEX 26.1, Oracle now recommends in new installations, ORDS should be installed before APEX."*

```
JDK 21  →  Database 26ai  →  SGA/PGA + WORKAREA  →  ORDS  →  APEX  →  Patch  →  SQLcl
```

هذا عكس ما اعتادته الإصدارات السابقة. لا تتبع أدلة قديمة.

---

## 5. لماذا SQLcl 26.1.2 ولا 26.2

**26.2 يُفسد static files في APEXlang export** — لا ينظّف الملفات القديمة عند إعادة التصدير، فتتراكم بقايا من تصديرات سابقة داخل الحزمة، ويصير الـdiff في Git غير موثوق.

بما أن القاعدة الأولى في الدستور هي Export-First، وبما أن `git diff` هو آلية المراجعة البشرية، فإن تصديراً غير نظيف يُبطل الاثنين معاً.

**لا تُرقِّ SQLcl** حتى تتحقق من إصلاح هذا، وتُسجّل التحقق في ADR.

---

## 6. ما أُزيل في 26.1 — لا تبنِ عليه

| المُزال | البديل |
|---|---|
| JSON Application Export | APEXlang |
| CKEditor | Rich Text Editor المدمج |
| TinyMCE RTE | Rich Text Editor المدمج |
| CSSO (CSS Optimizer) | — |

**تغيير في `APEX_AI`:** دالتا `CHAT` و`GENERATE` تغيّر توقيعهما. أي مثال قبل 26.1 لن يعمل كما هو.

---

## 7. حدود المنصة

```
Oracle AI Database 26ai Free
   ├── 2 CPU
   ├── 2 GB RAM     ← APEX يحجز 1.5 GB
   └── 12 GB بيانات
```

**Phase 8 (Vector / RAG):** هذه الأحمال لا تتسع في ~548 MB المتبقية. خطّط لبيئة منفصلة — OCI Always Free أو جهاز آخر. لا تحاول عصرها محلياً.

---

## 8. روابط دائمة

| المرجع | الرابط |
|---|---|
| متطلبات التثبيت | https://docs.oracle.com/en/database/oracle/apex/26.1/htmig/apex-installation-requirements.html |
| تحميلات APEX | https://www.oracle.com/tools/downloads/apex-downloads/ |
| Known Issues 26.1 | https://www.oracle.com/tools/downloads/apex-downloads/apex-261-known-issues/ |
| توثيق APEX 26.1 | https://docs.oracle.com/en/database/oracle/apex/26.1/ |
| ORDS | https://www.oracle.com/database/sqldeveloper/technologies/db-actions/download/ |
| SQLcl | https://www.oracle.com/database/sqldeveloper/technologies/sqlcl/download/ |
| Oracle Skills | https://github.com/oracle/skills |
| utPLSQL | https://www.utplsql.org/ |

---

## سجل التغيير

| التاريخ | التغيير |
|---|---|
| 2026-08-17 | إنشاء الملف. توثيق متطلبات الذاكرة الرسمية و`WORKAREA_SIZE_POLICY` وترتيب ORDS-قبل-APEX وسياسة الترقيع. |
