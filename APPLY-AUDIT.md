# تطبيق نتائج الجرد على `D:\apex-ai-lab`

ثلاثة ملفات، ثم إيداع واحد.

---

## 1 · انسخ الملفين

| نزّل من هنا | ضعه في |
|---|---|
| `environment-audit.md` | `D:\apex-ai-lab\docs\00-input\environment-audit.md` (استبدل القالب) |
| `ADR-001-jdk-21-alongside-26.md` | `D:\apex-ai-lab\docs\05-decisions\ADR-001-jdk-21-alongside-26.md` (جديد) |

---

## 2 · حدّث `STATE.md`

**أ ·** في جدول «الآن»:

```diff
- | **الخطوة** | 1 من 14 — جرد البيئة (Environment Audit) |
- | **آخر تحديث** | 2026-08-17 |
- | **الحالة** | 🟡 لم يبدأ |
+ | **الخطوة** | 2 من 14 — تثبيت JDK 21 LTS |
+ | **آخر تحديث** | 2026-08-17 |
+ | **الحالة** | 🟢 جارٍ |
```

**ب ·** في قائمة التثبيت:

```diff
- [ ]  1. جرد البيئة — لا تثبّت شيئاً قبل معرفة الموجود
- [ ]  2. JDK 21 LTS
+ [x]  1. جرد البيئة — لا تثبّت شيئاً قبل معرفة الموجود
+ [ ]  2. JDK 21 LTS  ← بجوار JDK 26، لا محلّه (ADR-001)
```

**ج ·** في «قرارات معلّقة» استبدل `_(لا شيء)_` بـ:

```markdown
| القرار | الحالة | المرجع |
|---|---|---|
| JDK 21 بجوار 26 لا محلّه | ✅ محسوم | ADR-001 |
| نموذج Ollama: 7B مكمَّم (Q4) | 🟡 مبدئي — يُراجع في الخطوة 13 | audit §5.1 |
```

**د ·** أضف سطراً في «سجل الجلسات»:

```markdown
| 2026-08-17 | Phase 0 | جرد البيئة مكتمل — كُشف تعارض JDK 26 مع ORDS | تثبيت JDK 21 |
```

---

## 3 · احذف الملفات المؤقتة

```powershell
cd D:\apex-ai-lab
Remove-Item audit-output.txt, collect-audit.ps1
```

> `audit-output.txt` يحوي اسم جهازك ومسارات — لا يُودَع.
> `collect-audit.ps1` أدّى غرضه.

إن أردت إبقاء السكربت لإعادة الجرد لاحقاً، أضف بدلاً من حذفه:

```powershell
Add-Content .gitignore "`naudit-output.txt"
```

---

## 4 · أودِع وادفع

```powershell
git add docs/00-input/environment-audit.md docs/05-decisions/ADR-001-jdk-21-alongside-26.md STATE.md
git status
git commit -m "docs: complete Phase 0 environment audit

Machine is unusually clean: no prior Oracle install, no conflicting
services, all default ports free, and not a single relevant environment
variable set at Machine or User scope. Nothing needs deleting.

One blocking conflict found: JDK 26 is installed but ORDS supports only
Java 17 or 21. Installing 21 alongside rather than replacing 26, since
nothing is known to depend on 26 and removal carries risk without
benefit. Recorded as ADR-001.

Also noted: javapath symlinks are broken (java -version fails despite
java being on PATH), resolved by putting %JAVA_HOME%\bin ahead of it."
git push
```

---

## 5 · تحقّق

```powershell
git --no-pager log --oneline -3
git status
```

المتوقع: الإيداع في الأعلى، والشجرة نظيفة، و`up to date with origin/main`.

---

## ثم — الخطوة 2

اقرأ **ADR-001** كاملاً قبل التنفيذ. خلاصته:

```
1. ثبّت JDK 21 LTS  (لا تحذف JDK 26)
2. JAVA_HOME  →  مسار jdk-21  على مستوى Machine
3. %JAVA_HOME%\bin  في مقدمة PATH
4. أغلق الطرفية وافتح جديدة
5. java -version  →  يجب أن يعرض 21.x.x
```

الصق لي ناتج التحقق حين تنتهي.
