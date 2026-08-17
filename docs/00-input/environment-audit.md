# Environment Audit — جرد البيئة

> **Phase 0 · الخطوة 1** — تُملأ **قبل** تثبيت أي شيء.
>
> الغرض: معرفة ما هو مثبَّت فعلاً قبل تغيير أي شيء.
> حذف متغير بيئة دون معرفة من يستخدمه يكسر ما كان يعمل.

| | |
|---|---|
| **التاريخ** | `____-__-__` |
| **الجهاز** | |
| **نظام التشغيل** | Windows 11 Pro x64 · Build `_____` |
| **المنفّذ** | |

---

## 1. Java

```powershell
java -version
where java
echo %JAVA_HOME%
```

| البند | الناتج | ملاحظة |
|---|---|---|
| `java -version` | | المطلوب لاحقاً: **21 LTS** |
| مسار `java` | | إن تعدّدت المسارات، سجّلها كلها |
| `JAVA_HOME` | | |

**نسخ Java أخرى مثبَّتة؟** (Program Files\Java، ‏Program Files\Eclipse Adoptium، …)

```
```

> ⚠️ إن وُجدت نسخة قديمة تخدم برنامجاً آخر، **لا تحذفها**. أضف 21 واضبط `JAVA_HOME` عليها.

---

## 2. متغيرات البيئة الحسّاسة

```powershell
echo %JAVA_TOOL_OPTIONS%
echo %ORACLE_HOME%
echo %TNS_ADMIN%
echo %ORACLE_SID%
echo %PATH%
```

| المتغيّر | القيمة الحالية | من يستخدمه؟ | القرار |
|---|---|---|---|
| `JAVA_TOOL_OPTIONS` | | | ☐ إبقاء ☐ تعديل ☐ حذف |
| `ORACLE_HOME` | | | ☐ إبقاء ☐ تعديل ☐ حذف |
| `TNS_ADMIN` | | | ☐ إبقاء ☐ تعديل ☐ حذف |
| `ORACLE_SID` | | | ☐ إبقاء ☐ تعديل ☐ حذف |

> ⛔ **لا تملأ عمود «القرار» قبل ملء عمود «من يستخدمه».**
> `JAVA_TOOL_OPTIONS` تحديداً قد يخدم ORDS أو أداة Java قائمة — حذفه يكسرها صامتاً.

**إن كان أيٌّ منها مضبوطاً، ما البرنامج الذي ضبطه؟**

```
```

---

## 3. Oracle مثبَّت مسبقاً؟

```powershell
Get-Service | Where-Object {$_.Name -like "*Oracle*"}
Get-ChildItem "C:\app" -ErrorAction SilentlyContinue
Get-ChildItem "C:\oracle" -ErrorAction SilentlyContinue
```

| البند | الناتج |
|---|---|
| خدمات Oracle | |
| مجلدات تثبيت | |
| نسخة قاعدة قائمة | |
| ORDS قائم؟ | |

> إن وُجد تثبيت Oracle سابق: **قرّر صراحةً** — تعايُش أم إزالة؟ سجّل القرار كـ ADR في `docs/05-decisions/`.

---

## 4. المنافذ

```powershell
netstat -ano | findstr :1521
netstat -ano | findstr :8080
netstat -ano | findstr :11434
```

| المنفذ | الاستخدام المخطَّط | مشغول؟ | العملية (PID / الاسم) |
|---|---|:---:|---|
| `1521` | Oracle Listener | ☐ | |
| `8080` | ORDS | ☐ | |
| `11434` | Ollama | ☐ | |

> إن كان `8080` مشغولاً (شائع مع Tomcat أو Jenkins)، **قرّر الآن**: تحرير المنفذ أم تشغيل ORDS على منفذ آخر؟ وثّق الاختيار — سيظهر في كل رابط لاحقاً.

**القرار:**

```
```

---

## 5. الموارد المتاحة

```powershell
Get-CimInstance Win32_ComputerSystem | Select-Object TotalPhysicalMemory
Get-CimInstance Win32_Processor      | Select-Object Name, NumberOfCores
Get-PSDrive C | Select-Object Used, Free
```

| المورد | المتاح | الحد الأدنى المطلوب |
|---|---|---|
| RAM الكلي | | 26ai Free يسقُف نفسه عند **2 GB** |
| المعالج / الأنوية | | 26ai Free يستخدم **2 CPU** |
| مساحة `C:` الحرّة | | **≥ 15 GB** (APEX 670 MB–1.18 GB + قاعدة + مساحة عمل) |

> راجع `REFERENCES.md` §2.3 لتفصيل مساحة القرص.

---

## 6. الأدوات الأخرى

```powershell
git --version
code --version
sql -version
ollama --version
```

| الأداة | مثبَّتة؟ | الإصدار | مطلوب |
|---|:---:|---|---|
| Git | ☐ | | أي إصدار حديث |
| VS Code | ☐ | | + Oracle SQL Developer extension |
| SQLcl | ☐ | | **26.1.2** — لا 26.2 |
| Ollama | ☐ | | |
| Node.js / npx | ☐ | | لـ `npx skills add` |

---

## 7. الخلاصة والقرارات

**ما هو موجود ويبقى كما هو:**

```
```

**ما يحتاج تثبيتاً:**

```
```

**ما يحتاج تغييراً — ولماذا:**

```
```

**مخاطر أو تعارضات اكتُشفت:**

```
```

---

## 8. البوابة

```
[ ] كل الأقسام أعلاه مملوءة — لا حقل فارغ
[ ] كل متغيّر بيئة له قرار مُعلَّل، لا حذف عشوائي
[ ] تعارضات المنافذ محسومة وموثّقة
[ ] الموارد تكفي الحد الأدنى
[ ] هذا الملف مُودَع في Git
```

> ⛔ **لا تنتقل إلى الخطوة 2 (تثبيت JDK 21) قبل اكتمال القائمة.**
> بعد الإيداع، حدّث `STATE.md`: علّم الخطوة 1 ✅ وانقل «الخطوة» إلى `2 من 14`.
