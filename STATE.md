# STATE — الحالة الحالية

> حدّث هذا الملف في نهاية كل جلسة عمل. هو دفاعك الأول ضد فقدان الزخم.

---

## الآن

| | |
|---|---|
| **المرحلة** | Phase 0 — المعمل |
| **الخطوة** | 11 من 14 — REST-enable على schema المشروع |
| **آخر تحديث** | 2026-08-18 |
| **الحالة** | 🟢 الأنبوب يعمل — التحقق الأساسي مكتمل |

---

## Phase 0 — لوحة التقدّم

### التثبيت

```
[x]  1. جرد البيئة — لا تثبّت شيئاً قبل معرفة الموجود
[x]  2. JDK 21 LTS                      Temurin 21.0.12+8 (ADR-001)
[x]  3. مراجعة متغيرات البيئة           لا شيء يُحذف — الجرد أثبته
[x]  4. Oracle AI Database 26ai Free    23.26.2.0.0 · FREE / FREEPDB1
[x]  5. SGA=1536M + PGA=512M            ضبطه المثبِّت تلقائياً
[x]  6. WORKAREA_SIZE_POLICY = AUTO     تلقائي
[x]  7. ORDS 26.2.2                     D:\oracle\ords + config منفصل
[x]  8. APEX 26.1.0                     VALID · 0 كائن معطوب
[x]  9. Patch Set Bundle                ⛔ متجاوَز — ADR-002
[x] 10. SQLcl 26.1.2                    D:\oracle\sqlcl · thin mode
[ ] 11. REST-enable على schema APEXLAB
[ ] 12. Git + VS Code + Oracle SQL Developer extension
[ ] 13. Ollama + نموذج محلي + Generative AI Service في APEX
[x] 14. npx skills add oracle/skills    .agents/skills (غير مُودَعة)
```

### معايير الإنهاء (Definition of Done)

```
[x] docs/00-input/environment-audit.md مكتوب ومُودَع
[x] java -version                           → 21.0.12
[x] SHOW PARAMETER sga_target               → 1536M
[x] SHOW PARAMETER pga_aggregate_target     → 512M
[x] SHOW PARAMETER workarea_size_policy     → AUTO
[x] ORDS يستجيب على :8080/ords
[x] SELECT version_no FROM apex_release;    → 26.1.0
[x] رقم الـpatch موثَّق في REFERENCES.md     → متجاوَز بـ ADR-002
[x] sql -version                            → 26.1.2
[ ] schema المشروع REST-enabled
[x] تطبيق تجريبي بصفحة واحدة أُنشئ يدوياً    → app 100 "test"
[x] apex export -exptype apexlang           → نجح
[x] تعديل يدوي لعنوان الصفحة في ملف .apx
[x] apex validate                           → نجح
[x] apex import                             → نجح
[x] ⭐ التطبيق المعدَّل يُفتح ويعمل فعلاً في المتصفح
[ ] Ollama يرد على استدعاء من APEX
[x] oracle/skills موجودة في .agents/skills/
```

> ⛔ **البوابة:** لا تنتقل إلى Phase 1 قبل اكتمال القائمة **كلها**.
> ⭐ **أهم بند تحقق بالفعل:** دورة `export → edit → validate → import` تعمل يدوياً،
> والتعديل ظهر في المتصفح. هذا أساس كل ما بعده.

---

## البيئة المثبَّتة

| المكوّن | الإصدار | المسار |
|---|---|---|
| JDK | Temurin 21.0.12+8 | `C:\Program Files\Eclipse Adoptium\jdk-21.0.12.8-hotspot` |
| JDK (متعايش) | 26 — **لا يُحذف** | `C:\Program Files\Java\jdk-26` (ADR-001) |
| Database | 26ai Free 23.26.2.0.0 | `C:\app\HP\product\26ai\dbhomeFree` |
| ORDS | 26.2.2.r2041619 | `D:\oracle\ords` · config: `D:\oracle\ords-config` |
| APEX | 26.1.0 | `D:\oracle\apex` · images: `D:\oracle\apex\apex\images` |
| SQLcl | 26.1.2 | `D:\oracle\sqlcl` |
| Workspace | `APEXLAB` | schema `APEXLAB` · 100 MB |
| تطبيق الاختبار | 100 — `test` | `apex/apexlang/test/` |

### تكوينات حرجة — لا تعبث بها

```
plsql.gateway.mode = proxied      ← بدونه كل رابط f?p يرجع 404
db.servicename     = FREEPDB1     ← لا CDB$ROOT
APEX_260100        = LOCKED       ← schema المحرّك، يبقى مقفلاً
اتصال SQLcl        = thin         ← استخدم //host:port/service
PATH               = لا dbhomeFree ← يُجبر SQLcl على OCI المكسور
```

---

## خريطة المراحل

| Phase | الوصف | المدة | الحالة |
|---|---|---|---|
| 0 | المعمل | 3 أسابيع | 🟢 ~85% |
| 1 | APEX 26.1 عملياً | 2 | ⬜ |
| 2 | APEXlang بعمق | 3 | ⬜ |
| 3 | Oracle 26ai بما يلزم | 4 | ⬜ |
| 4 | أول دور (Analyst) | 2 | ⬜ |
| 5 | بقية الأدوار | 5 | ⬜ |
| 6 | المشروع التطبيقي | 12 | ⬜ |
| 7 | التصلّب | 4 | ⬜ |
| 8 | الاستكشاف المشروط | 5 | ⬜ |

🟢 مكتمل · 🟡 جارٍ · ⬜ لم يبدأ · 🔴 معطّل

---

## معطّل حالياً

_(لا شيء)_

---

## قرارات معلّقة

| القرار | الحالة | المرجع |
|---|---|---|
| JDK 21 بجوار 26 لا محلّه | ✅ محسوم | ADR-001 |
| المضي بلا Patch Set Bundle | ✅ محسوم | ADR-002 |
| فرض LF على ملفات APEXlang | ✅ محسوم | ADR-003 |
| نموذج Ollama: 7B مكمَّم (Q4) | 🟡 مبدئي | audit §5.1 — يُحسم في الخطوة 13 |

---

## سجل الجلسات

| التاريخ | المرحلة | ما أُنجز | التالي |
|---|---|---|---|
| 2026-08-16 | Phase 0 | إنشاء المستودع والدستور وعقود الأدوار | جرد البيئة |
| 2026-08-17 | Phase 0 | مواءمة المستودع مع v2.1 · قالب الجرد | تنفيذ الجرد |
| 2026-08-18 | Phase 0 | **الجرد · JDK 21 · 26ai · ORDS · APEX · SQLcl · ⭐ الأنبوب يعمل** | REST-enable ثم Ollama |

### تفاصيل جلسة 2026-08-18

**أُنجز:**
- جرد البيئة كشف تعارض JDK 26 مع ORDS قبل التثبيت لا بعده
- ثلاثة ADRs موثّقة (JDK · Patch · LF)
- التثبيت الكامل بالترتيب: JDK → 26ai → ORDS → APEX
- ⭐ دورة `export → edit → validate → import` تعمل والتعديل ظهر في المتصفح

**عقبات حُلّت:**
| العقبة | الحل |
|---|---|
| `java -version` يفشل رغم وجوده في PATH | وصلات `javapath` مكسورة — عولجت بـ `%JAVA_HOME%\bin` في المقدمة |
| ORDS اتصل بـ `CDB$ROOT` وعرض تثبيتاً على `PDB$SEED` | أُلغي وأُعيد بـ `S` → `FREEPDB1` صراحةً |
| كل رابط `f?p` يرجع 404 رغم سلامة APEX | `plsql.gateway.mode = DISABLED` → `proxied` |
| SQLcl `NoClassDefFoundError` | `sql.exe` مبتور من `dbhomeFree\bin` يسبق SQLcl في PATH |
| SQLcl يبني `jdbc:oracle:oci8:` | إخراج `dbhomeFree` من PATH + صيغة `//host:port/service` |
| Git يحوّل LF إلى CRLF في ملفات APEXlang | `.gitattributes` — ADR-003 |
