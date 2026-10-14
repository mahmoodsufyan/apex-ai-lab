# Oracle APEX AI Lab

مستودع هندسة تطبيقات Oracle APEX بمساعدة AI، مبني على **APEX 26.1 + APEXlang + Oracle AI Database 26ai**.

> **القاعدة الوحيدة التي إن حفظتها كفت:**
> الـ AI لا يكتب `.apx` من الصفر. يعدّل ملفات مصدَّرة حقيقية، ويُتحقَّق منها قبل الاستيراد.

---

## البدء

```bash
# 1. Connection settings (SCR-001)
cp scripts/env.local.template.sh scripts/env.local.sh
# Edit SQLCL_CONNECTION, APEX_WORKSPACE and APEX_APP_ID as declarative data only

# 2. Skills الرسمية من Oracle
npx skills add oracle/skills/apex
npx skills add oracle/skills/db

# 3. صلاحيات التنفيذ
chmod +x scripts/*.sh

# 4. أول تصدير
sh scripts/export.sh
```

---

## الهيكل

```
CONSTITUTION.md      ← الدستور: القواعد الست ومصفوفة الصلاحيات
REFERENCES.md        ← الإصدارات ومتطلبات التثبيت — الموضع الوحيد للأرقام
STATE.md             ← أين أنت الآن — حدّثه كل جلسة

.claude/
  CLAUDE.md          ← سياق البيئة (Codex: انسخه إلى AGENTS.md)
  skills/            ← من oracle/skills — لا تكتبها بنفسك

roles/               ← عقود الأدوار الأربعة
  1-analyst/         ← متطلبات
  2-architect/       ← نموذج بيانات + معمارية
  3-builder/         ← تنفيذ
  4-adversary/       ← أمن + أداء + مراجعة

docs/
  00-input/          ← مدخلاتك الخام
  01-business/       ← ANALYST
  02-requirements/   ← ANALYST
  03-data-model/     ← ARCHITECT
  04-architecture/   ← ARCHITECT
  05-decisions/      ← ARCHITECT (ADRs)

db/                  ← BUILDER
apex/apexlang/       ← BUILDER — مصدر الحقيقة للتطبيق
tests/               ← BUILDER
reviews/             ← ADVERSARY فقط
evals/               ← قياس جودة الأدوار
scripts/             ← أتمتة
```

---

## الأدوار

```
     مُدخلاتك
        │
        ▼
   [1] ANALYST      متطلبات + معايير قبول
        │
     🚦 بوابة بشرية
        ▼
   [2] ARCHITECT    ERD + خريطة صفحات + ADRs
        │
     🚦 بوابة بشرية
        ▼
   [3] BUILDER      PL/SQL API → APEXlang
        │
     🤖 validate + utPLSQL
        ▼
   [4] ADVERSARY    أمن + أداء + مراجعة كود
        │
     🚦 PASS / FAIL / BLOCKED
        ▼
   [5] RELEASE      سكربت، ليس AI
```

**الـ Orchestrator هو أنت.** البوابات الأربع هي نقاط قرارك.

### طريقة الاستخدام

في بداية كل جلسة:

```
اقرأ CONSTITUTION.md و roles/2-architect/ROLE.md.
أنت الآن ARCHITECT. التزم بمصفوفة الصلاحيات.
المهمة: <...>
```

ثم أعطِ **الملفات ذات الصلة فقط** — لا المستودع كله.

---

## الأوامر

| الأمر | الوظيفة |
|---|---|
| `sh scripts/export.sh` | APEX → `apex/apexlang/` — شغّله أولاً دائماً |
| `sh scripts/validate.sh` | تحقق قبل الاستيراد |
| `sh scripts/import.sh` | ⚠️ يستبدل التطبيق كاملاً — بموافقة صريحة |
| `sh scripts/release.sh` | بوابة الإصدار GO/NO-GO |

---

## البيئة

```
Oracle AI Database 26ai Free   ← 2 CPU · 2 GB RAM · 12 GB
Oracle APEX 26.1               ← + Patch Bundle 39179920 (إلزامي)
ORDS 26.1.1+                   ← يُثبَّت قبل APEX
SQLcl 26.1.2                   ← ليس 26.2
JDK 21 LTS
Ollama                         ← LLM محلي، صفر تكلفة
```

⚠️ **قيد الذاكرة حقيقي:** APEX وحده يطلب SGA 1200MB + PGA 300MB من أصل 2 GB. الهامش الفعلي ~500 MB. صمّم على هذا الأساس.

---

## الوثائق المرجعية

| الملف | المحتوى | متى تقرأه |
|---|---|---|
| `CONSTITUTION.md` | القواعد الملزمة | **كل جلسة، كل دور** |
| `STATE.md` | أين نحن الآن | بداية ونهاية كل جلسة |
| `docs/PLAN.md` | الخطة المعتمَدة — 8 مراحل / 40 أسبوعاً | عند بداية كل مرحلة |
| `REFERENCES.md` | الإصدارات · متطلبات التثبيت · سياسة الترقيع | عند التثبيت أو الترقية |

عند التعارض: **`CONSTITUTION.md` يسبق `docs/PLAN.md`.**
وأرقام الإصدارات في `REFERENCES.md` **وحده** — لا تُكرَّر في غيره.

---

## القيود المعروفة في APEX 26.1

```
❌ لا استيراد صفحة مفردة — التطبيق كاملاً فقط
❌ لا rollback بعد الاستيراد
❌ runtime data لا تُصدَّر (report settings, subscriptions, workflow instances)
⚠️ يتطلب schema واحداً على الأقل REST-enabled
⚠️ SQLcl 26.2 يُفسد static files — ابقَ على 26.1.2
```
