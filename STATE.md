# STATE — الحالة الحالية

> حدّث هذا الملف في نهاية كل جلسة عمل. هو دفاعك الأول ضد فقدان الزخم.

---

## الآن

| | |
|---|---|
| **المرحلة** | Phase 0 — المعمل |
| **الخطوة** | 1 من 13 — تثبيت JDK 21 LTS |
| **آخر تحديث** | 2026-08-16 |
| **الحالة** | 🟡 لم يبدأ |

---

## Phase 0 — لوحة التقدّم

### التثبيت

```
[ ]  1. JDK 21 LTS
[ ]  2. حذف JAVA_TOOL_OPTIONS و ORACLE_HOME و TNS_ADMIN
[ ]  3. Oracle AI Database 26ai Free   (SID=FREE, PDB=FREEPDB1)
[ ]  4. رفع SGA=1200M و PGA=300M       ← قبل APEX
[ ]  5. ORDS 26.1.1+                    ← قبل APEX
[ ]  6. APEX 26.1
[ ]  7. Patch Bundle 39179920           ← إلزامي
[ ]  8. SQLcl 26.1.2                    ← لا 26.2
[ ]  9. REST-enable على schema المشروع
[ ] 10. Git + VS Code + Oracle SQL Developer extension
[ ] 11. Ollama + نموذج محلي
[ ] 12. Generative AI Service في APEX يشير إلى Ollama
[ ] 13. npx skills add oracle/skills/apex && oracle/skills/db
```

### معايير الإنهاء (Definition of Done)

```
[ ] SELECT version_no FROM apex_release;   → 26.1.x
[ ] SHOW PARAMETER sga_target               → 1200M
[ ] sql -version                            → 26.1.2+
[ ] java -version                           → 21
[ ] ORDS يستجيب على :8080/ords
[ ] schema المشروع REST-enabled
[ ] Patch 39179920 مطبَّق ومُتحقَّق منه
[ ] تطبيق تجريبي بصفحة واحدة أُنشئ يدوياً
[ ] apex export -exptype apexlang           → نجح
[ ] تعديل يدوي لعنوان الصفحة في ملف .apx
[ ] apex validate                           → نجح
[ ] apex import                             → نجح والتغيير ظاهر
[ ] Ollama يرد على استدعاء من APEX
[ ] oracle/skills موجودة في .claude/skills/
```

> ⛔ **البوابة:** لا تنتقل إلى Phase 1 قبل اكتمال القائمة **كلها**.
> أهم بند: دورة `export → edit → validate → import`. إن لم يعمل الأنبوب يدوياً، لن يُصلحه أي AI.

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
