# ADR-001 — تثبيت JDK 21 بجوار JDK 26 بدل استبداله

| | |
|---|---|
| **الحالة** | ✅ مقبول |
| **التاريخ** | 2026-08-17 |
| **المرحلة** | Phase 0 · الخطوة 2 |
| **القرار مبني على** | `docs/00-input/environment-audit.md` §1 |

---

## السياق

كشف جرد البيئة أن الجهاز يحمل **JDK 26** وحده:

```
C:\Program Files\Java\jdk-26        (مثبَّت على القرص)
JDK 26                              (مُسجَّل في السجل)
JAVA_HOME                           (غير مضبوط)
java -version                       (يفشل — javapath مكسور)
```

وORDS — وهو مكوّن إلزامي في الأنبوب — **لا يدعم Java 26**:

> *"Oracle REST Data Services requires Java 17, or 21. The supported Java Runtime Environments are: Oracle Java 17, Oracle Java 21, Oracle GraalVM EE for Java 17, Oracle GraalVM EE for Java 21."*
> — [ORDS Installation Checklist §1.1](https://docs.oracle.com/en/database/oracle/oracle-rest-data-services/26.1/ordig/installing-REST-data-services.html)

القائمة **حصرية**، وتتكرر بلا تغيير في كل Release Notes حتى 25.4.2. وORDS يفحص النسخة عند التشغيل ويرفض غير المدعوم برسالة صريحة.

خطة المشروع تحدّد **JDK 21 LTS** أصلاً (`REFERENCES.md` §1) — فالمطلوب سدّ الفجوة، لا مراجعة الاختيار.

---

## الخيارات المطروحة

### أ · إزالة JDK 26 وتثبيت 21 محلّه

- ✅ بيئة Java واحدة، لا لبس
- ❌ يخالف قاعدة «تحقّق قبل الحذف» — لا نعرف ما يعتمد على 26
- ❌ الإزالة قد تكسر أدوات صامتة (أدوات بناء، IDEs، تطبيقات Java)
- ❌ **مُخاطرة بلا مقابل**: لا شيء في الخطة يستفيد من غياب 26

### ب · إبقاء 26 وتثبيت 21 بجواره ✅ **المختار**

- ✅ لا كسر لشيء قائم
- ✅ `JAVA_HOME` يحسم أي نسخة تُستخدم — وORDS يقرأه
- ✅ تعايُش نسخ JDK ممارسة معيارية على Windows
- ✅ قابل للتراجع: تغيير `JAVA_HOME` يعكس القرار في ثانية
- ⚠️ يتطلب انضباطاً في ترتيب PATH

### ج · محاولة تشغيل ORDS على 26

- ❌ خارج مصفوفة الدعم الرسمية
- ❌ ORDS قد يرفض التشغيل صراحةً
- ❌ لو عمل، فأي عطل لاحق سيُعزى إلى نسخة Java — وقتٌ ضائع في تشخيص وهمي
- ❌ **لا يُبنى مشروع 40 أسبوعاً على تكوين غير مدعوم**

---

## القرار

**نثبّت JDK 21 LTS بجوار JDK 26. لا نحذف شيئاً.**

`JAVA_HOME` يشير إلى 21، و`%JAVA_HOME%\bin` يسبق كل مسار Java آخر في PATH.

---

## التنفيذ

**1 · ثبّت JDK 21 LTS**

من Oracle أو Eclipse Temurin. المسار المتوقع:
`C:\Program Files\Java\jdk-21` أو `C:\Program Files\Eclipse Adoptium\jdk-21...`

**2 · اضبط `JAVA_HOME` على مستوى Machine**

```powershell
# PowerShell كمسؤول — عدّل المسار حسب ما ثبّتّه فعلاً
[Environment]::SetEnvironmentVariable('JAVA_HOME', 'C:\Program Files\Java\jdk-21', 'Machine')
```

**3 · ضع `%JAVA_HOME%\bin` في مقدمة PATH**

```powershell
$p = [Environment]::GetEnvironmentVariable('Path','Machine')
[Environment]::SetEnvironmentVariable('Path', "%JAVA_HOME%\bin;$p", 'Machine')
```

> هذا يعالج أيضاً وصلات `javapath` المكسورة (جرد البيئة §1.2) بتخطّيها.

**4 · أغلق الطرفية وافتح واحدة جديدة، ثم تحقّق**

```powershell
java -version          # المتوقع: 21.x.x
echo $env:JAVA_HOME    # المتوقع: مسار jdk-21
where java             # المتوقع: jdk-21\bin\java.exe أولاً
```

---

## معايير القبول

```
[ ] java -version يعرض 21.x.x
[ ] JAVA_HOME مضبوط على Machine ويشير إلى JDK 21
[ ] where java يُظهر jdk-21\bin\java.exe في المقدمة
[ ] C:\Program Files\Java\jdk-26 ما زال موجوداً — لم يُحذف
[ ] ORDS يُقلع لاحقاً بلا شكوى من نسخة Java
```

---

## العواقب

### إيجابية

- ORDS يعمل على تكوين مدعوم رسمياً
- لا شيء كان يعمل انكسر
- التراجع بتغيير `JAVA_HOME` وحده

### سلبية

- نسختا JDK على الجهاز — لبس محتمل عند التشخيص
- أي أداة تتجاهل `JAVA_HOME` وتقرأ PATH مباشرة قد تلتقط نسخة غير متوقعة
- **التخفيف:** عند أي عطل متعلق بـ Java، ابدأ بـ `java -version` و`echo $env:JAVA_HOME`

### مُراجَعة

يُعاد النظر في هذا القرار إذا أعلنت Oracle دعم Java 26 في ORDS. حتى ذلك الحين: **21 هو الأساس.**

---

## المراجع

- [ORDS Installation Checklist §1.1 — System Requirements](https://docs.oracle.com/en/database/oracle/oracle-rest-data-services/26.1/ordig/installing-REST-data-services.html)
- [ORDS Release Notes 25.4.2 — Supported Java Versions](https://www.oracle.com/tools/ords/ords-relnotes-25.4.2.html)
- `REFERENCES.md` §1 — Reference Stack
- `docs/00-input/environment-audit.md` §1 — نتائج الجرد
