# STATE — الحالة الحالية

> حدّث هذا الملف في نهاية كل جلسة عمل. هو دفاعك الأول ضد فقدان الزخم.

---

## الآن

| | |
|---|---|
| **المرحلة** | Phase 0 — المعمل |
| **الخطوة** | 1 من 14 — جرد البيئة (Environment Audit) |
| **آخر تحديث** | 2026-08-17 |
| **الحالة** | 🟡 لم يبدأ |

---

## Phase 0 — لوحة التقدّم

### التثبيت

```
[ ]  1. جرد البيئة — لا تثبّت شيئاً قبل معرفة الموجود
[ ]  2. JDK 21 LTS
[ ]  3. مراجعة متغيرات البيئة — تحقّق قبل الحذف، لا تحذف عشوائياً
[ ]  4. Oracle AI Database 26ai Free   (SID=FREE, PDB=FREEPDB1)
[ ]  5. SGA=1200M + PGA=300M           ← متطلب رسمي، قبل APEX
[ ]  6. WORKAREA_SIZE_POLICY = AUTO    ← متطلب رسمي، قبل APEX
[ ]  7. ORDS 26.1.1+                    ← قبل APEX (توصية Oracle في 26.1)
[ ]  8. APEX 26.1
[ ]  9. أحدث Patch Set Bundle           ← إلزامي — راجع REFERENCES.md
[ ] 10. SQLcl 26.1.2                    ← لا 26.2 (يُفسد static files)
[ ] 11. REST-enable على schema المشروع
[ ] 12. Git + VS Code + Oracle SQL Developer extension
[ ] 13. Ollama + نموذج محلي + Generative AI Service في APEX
[ ] 14. npx skills add oracle/skills/apex && oracle/skills/db
```

### الخطوة 1 — ماذا تعني «جرد البيئة»

```
java -version                 ما المثبَّت من Java؟
echo %JAVA_HOME%              وأين؟
echo %ORACLE_HOME%            هل ثمة Oracle قائم؟
echo %TNS_ADMIN%
echo %JAVA_TOOL_OPTIONS%      ← قد يخدم ORDS قائماً. تحقّق قبل الحذف.
netstat -ano | findstr :8080  هل المنفذ مشغول؟
netstat -ano | findstr :1521
```

سجّل الناتج في `docs/00-input/environment-audit.md` **قبل** تثبيت أي شيء.
حذف متغير بيئة دون معرفة من يستخدمه يكسر ما كان يعمل.

### معايير الإنهاء (Definition of Done)

```
[ ] docs/00-input/environment-audit.md مكتوب ومُودَع
[ ] java -version                           → 21
[ ] SHOW PARAMETER sga_target               → 1200M (بعد restart)
[ ] SHOW PARAMETER pga_aggregate_target     → 300M  (بعد restart)
[ ] SHOW PARAMETER workarea_size_policy     → AUTO
[ ] ORDS يستجيب على :8080/ords
[ ] SELECT version_no FROM apex_release;    → 26.1.3 أو أحدث
[ ] رقم الـpatch المطبَّق موثَّق في REFERENCES.md
[ ] sql -version                            → 26.1.2
[ ] schema المشروع REST-enabled
[ ] تطبيق تجريبي بصفحة واحدة أُنشئ يدوياً
[ ] apex export -exptype apexlang           → نجح
[ ] تعديل يدوي لعنوان الصفحة في ملف .apx
[ ] apex validate                           → نجح
[ ] apex import                             → نجح والتغيير ظاهر
[ ] ⭐ التطبيق المعدَّل يُفتح ويعمل فعلاً في المتصفح
[ ] Ollama يرد على استدعاء من APEX
[ ] oracle/skills موجودة في .claude/skills/
```

> ⛔ **البوابة:** لا تنتقل إلى Phase 1 قبل اكتمال القائمة **كلها**.
> أهم بند: دورة `export → edit → validate → import`. إن لم يعمل الأنبوب يدوياً، لن يُصلحه أي AI.
> ولاحظ البند المميّز بـ ⭐: «الاستيراد نجح» ليست نهاية المطاف — **التطبيق يجب أن يعمل**.

---

## خريطة المراحل

| Phase | الوصف | المدة | الحالة |
|---|---|---|---|
| 0 | المعمل | 3 أسابيع | 🟡 جارٍ |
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

_(لا شيء)_

---

## سجل الجلسات

| التاريخ | المرحلة | ما أُنجز | التالي |
|---|---|---|---|
| 2026-08-16 | Phase 0 | إنشاء هيكل المستودع والدستور وعقود الأدوار | تثبيت JDK 21 |
