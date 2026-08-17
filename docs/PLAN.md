# PLAN — خطة Oracle APEX AI Engineering

> **الحالة:** معتمَدة · **التاريخ:** 2026-08-17
> مبنية على v2.1 FINAL مع تصحيحات موثّقة في §0.
>
> **علاقة هذا الملف بغيره:**
> - `CONSTITUTION.md` — القواعد المُلزِمة. عند التعارض، **الدستور يسبق**.
> - `REFERENCES.md` — أرقام الإصدارات ومتطلبات التثبيت. **لا تُكرَّر هنا.**
> - `STATE.md` — أين نحن الآن.
> - هذا الملف — **لماذا** و**بأي ترتيب**.

---

## 0. التصحيحات على v2.1

| # | ما قالته v2.1 | التصحيح | المصدر |
|---|---|---|---|
| 1 | «أرقام SGA/PGA ليست قاعدة Oracle عامة، بل lab configuration» | **متطلب تثبيت رسمي.** SGA ≥ 1200 MB · PGA ≥ 300 MB | Installation Guide §2.1.1 |
| 2 | لا ذكر لـ `WORKAREA_SIZE_POLICY` | **متطلب رسمي** = `AUTO`. في CDB على مستوى النظام | §2.1.2 |
| 3 | «لن نعتبر الـpatch إلزامياً إلا بعد التحقق» | **إلزامي.** يصلح 7 عللاً في APEXlang import/export | Known Issues 26.1 |
| 4 | ORDS قبل APEX (صواب، بلا تعليل) | **توصية Oracle الجديدة في 26.1** — ثُبِّتت كقاعدة معلَّلة | §2.3 |
| 5 | لا ذكر لـ `wwv_flow_imp` | **محظور صراحةً** في الدستور | — |
| 6 | «SQLcl 26.1.2» بلا سبب | السبب: **26.2 يُفسد static files** | `REFERENCES.md` §5 |
| 7 | الجداول بلا فواصل (`|` = صفر) | أُصلحت كلها | — |

---

## 1. الهدف

الوصول إلى مستوى **Advanced Oracle APEX AI Engineering**: بناء تطبيق APEX حقيقي بأنبوب AI منضبط، حيث الـAI أداة تحت حوكمة — لا مصدر حقيقة.

**ما هذا ليس:** ليس كورساً في prompt engineering، ولا محاولة لأتمتة كل شيء.

---

## 2. الفلسفة

```
الإنسان يقرّر  →  الـAI ينفّذ  →  Git يوثّق  →  البوابة تحكم
```

خمسة مبادئ:

1. **لا شيء يدخل المستودع بلا مراجعة بشرية فعلية.** `git diff` يُقرأ، لا يُتصفَّح.
2. **الـAI لا يخترع metadata.** يعدّل ما صُدِّر فعلاً.
3. **كل مخرَج يتتبع إلى `REQ-nnn`.** ما لا يتتبع = زحف نطاق.
4. **التعقيد يُكتسب بالألم، لا يُستبق.**
5. **معرفة متى لا تستخدم AI جزء من المهارة.**

---

## 3. القواعد الست

مفصَّلة في `CONSTITUTION.md`. ملخّصها:

| # | القاعدة | جوهرها |
|---|---|---|
| 1 | **Export First** | الـAI لا يولّد `.apx` من الصفر — يعدّل المُصدَّر. ولا يلمس `wwv_flow_imp` |
| 2 | **No Self Review** | من يكتب لا يحكم. Adversary لا يكتب كوداً |
| 3 | **Git Is the Truth** | لا ذاكرة الـAI، ولا حالة القاعدة |
| 4 | **Full Application Awareness** | الاستيراد يستبدل كل شيء — و`db/` له دورة حياة منفصلة |
| 5 | **Contract-Based Access** | كل دور يقرأ ويكتب مسارات محدّدة |
| 6 | **No Premature Complexity** | أقل هيكل يعمل |

---

## 4. Reference Stack

→ **`REFERENCES.md` §1.** لا تُكرَّر الأرقام هنا كي لا تتضارب النسختان.

---

## 5. الفريق

**4 أدوار LLM + سكربتا بوابة** (ضمن 6 سكربتات تشغيلية في `scripts/`).

```
                    HUMAN
                      │
                      ▼
                ┌───────────┐
                │  ANALYST  │   → docs/01-business, docs/02-requirements
                └─────┬─────┘
                      │
                  🚦 GATE 1        هل هذه فعلاً متطلباتي؟
                      │
                      ▼
                ┌────────────┐
                │ ARCHITECT  │   → docs/03-data-model, 04-architecture, 05-decisions
                └──────┬─────┘
                      │
                  🚦 GATE 2        موافقة على ERD وخريطة الصفحات
                      │
                      ▼
                ┌──────────┐
                │ BUILDER  │     → db/, apex/apexlang/, tests/
                └────┬─────┘
                      │
                  🤖 validate.sh   apex validate + utPLSQL
                      │
                      ▼
                ┌────────────┐
                │ ADVERSARY  │   → reviews/
                └──────┬─────┘
                      │
                  🚦 GATE 3        PASS / FAIL / BLOCKED
                      │
                      ▼
                  🤖 release.sh    GO / NO-GO
```

عقود الأدوار الكاملة في `roles/1-analyst/` … `roles/4-adversary/` — كل دور له `ROLE.md` و`INPUT.md` و`OUTPUT.md`.

**البوابات الثلاث بشرية. لا تُتجاوز.** البوابة المتجاوَزة تعني البناء على أساس غير معتمَد.

---

## 6. مصفوفة الصلاحيات

→ `CONSTITUTION.md`. `W` = يكتب · `R` = يقرأ · `—` = لا وصول.

الكتابة خارج المسار المصرَّح **انتهاك**. إن احتاج دور تعديل ملف خارج نطاقه: **يُبلغ ولا يفعل**.

---

## 7. Phase 0 — المعمل (3 أسابيع)

**14 خطوة.** القائمة الحيّة في `STATE.md`. المبدأ الحاكم:

> **الخطوة 1 هي جرد البيئة — لا تثبّت شيئاً قبل معرفة الموجود.**
> ولا تحذف متغير بيئة قبل معرفة من يستخدمه. `JAVA_TOOL_OPTIONS` قد يخدم ORDS قائماً.

ترتيب التثبيت الملزِم:

```
جرد → JDK 21 → 26ai → SGA/PGA + WORKAREA → ORDS → APEX → Patch → SQLcl
                      └── قبل APEX ──────────┘
```

**معيار الإنهاء الحقيقي** ليس «الاستيراد نجح»، بل:

> ⭐ **التطبيق المعدَّل يُفتح ويعمل فعلاً في المتصفح.**

إن لم يعمل أنبوب `export → edit → validate → import` **يدوياً**، فلن يُصلحه أي AI. هذه أهم بوابة في الخطة كلها.

---

## 8. Phase 1 — APEX 26.1 عملياً (2 أسبوع)

بناء صفحات يدوياً: Interactive Report · Form · Faceted Search · Modal · Validation · Process · Branch. لا AI بعد.

**الهدف:** أن تعرف كيف يبدو الصواب قبل أن تحكم على مخرجات الـAI.

---

## 9. Phase 2 — APEXlang بعمق (3 أسابيع)

قراءة بنية الحزمة المصدَّرة، تتبّع صفحة من `.apx` إلى الواجهة، تعديلات يدوية متدرّجة، فهم ما الذي يكسر الاستيراد ولماذا.

**مخرَج:** قدرة على قراءة `git diff` لملف APEXlang والحكم عليه — وهي شرط لكل ما بعدها.

---

## 10. Phase 3 — Oracle 26ai بما يلزم (4 أسابيع)

PL/SQL منظّم · طبقة API · utPLSQL · فهارس وخطط تنفيذ · أمان.

> **نقطة توقف أولى:** بعد هذه المرحلة أنت قوي تقنياً في APEX و APEXlang و26ai و PL/SQL — حتى لو توقفت هنا.

---

## 11. Phase 4 — أول دور: ANALYST (2 أسبوع)

دور واحد فقط. عقد مكتوب، مدخلات محدّدة، مخرجات محدّدة، بوابة بشرية.

كل استنتاج يُوسَم `[ASSUMPTION]`. كل غموض يذهب إلى `open-questions.md` — **ولا يحلّه الدور من نفسه.**

---

## 12. Phase 5 — بقية الأدوار (5 أسابيع)

Architect ثم Builder ثم Adversary — واحداً تلو الآخر، لا دفعة واحدة.

---

## 13. Prompt Evaluation

**لا نعدّل Prompt بالحدس.**

```
Prompt v1  →  Golden Dataset  →  Evaluation
                                     ↓
Prompt v2  →  نفس الـ Dataset  →  Evaluation
                                     ↓
                                  مقارنة
                                     ↓
                        v2 < v1؟  →  نتراجع
```

الـdataset في `evals/golden/`. النتائج في `evals/results/`.

**بلا هذا، «تحسين الـprompt» تخمين مُكلف.** هذه أهم إضافة منهجية في الخطة.

---

## 14. Phase 6 — المشروع الحقيقي (12 أسبوعاً)

**Purchase Requisition & Approval** — لا ERP كامل.

### الكيانات

```
DEPARTMENT · EMPLOYEE · PR_REQUEST · PR_LINE · PR_APPROVAL
```

### الفاعلون

`Requester` · `Manager` · `Procurement`

### سير العمل

```
Create → Add Lines → Submit → Manager Approval → Procurement Review → Approve / Reject
```

### الصفحات — ثمانٍ

| # | الصفحة | # | الصفحة |
|---|---|---|---|
| 1 | Login | 5 | Approval Inbox |
| 2 | Dashboard | 6 | Request Details |
| 3 | My Requests | 7 | Reports |
| 4 | Request Form | 8 | Administration |

### AI Agent داخل التطبيق

**Procurement Assistant** — أداة واحدة، ثلاث وظائف، **قراءة فقط**:

```
get_my_requests()
get_request_status()
summarize_pending_approvals()
```

⛔ **ممنوع في النسخة الأولى:** `Approve` · `Reject` · `Create` · `Delete`

يُبنى **بعد** استقرار التطبيق نفسه — لا قبله.

### Sprint Plan

| Sprint | المدة | النتيجة |
|:---:|---|---|
| 1 | 1 أسبوع | Analyst — متطلبات معتمَدة |
| 2 | 2 أسبوع | Architect — ERD + خريطة صفحات |
| 3 | 2 أسبوع | DB + APIs + Tests |
| 4 | 1 أسبوع | APEX skeleton + أول export |
| 5 | 3 أسابيع | APEXlang implementation |
| 6 | 1 أسبوع | Adversary review |
| 7 | 1 أسبوع | Fixes |
| 8 | 1 أسبوع | In-app AI Agent |

> **نقطة توقف ثانية:** بإتمام هذه المرحلة تكون قد بلغت المستوى المستهدف — بنيتَ أنبوباً كاملاً ومشروعاً حقيقياً.

---

## 15. Phase 7 — التصلّب (4 أسابيع)

utPLSQL شامل · Acceptance Tests · مراجعة أمنية · مراجعة أداء · GitHub Actions · توثيق.

---

## 16. Phase 8 — الاستكشاف المشروط (5 أسابيع)

OCI · Vector · RAG · Select AI · MCP.

> ⚠️ **شرط مسبق:** هذه الأحمال **لا تتسع** في ~548 MB المتبقية بعد حجز APEX من 2 GB.
> خطّط لبيئة منفصلة — OCI Always Free أو جهاز آخر. لا تحاول عصرها محلياً.

---

## 17. الجدول الزمني

| Phase | الوصف | المدة | التراكمي |
|:---:|---|:---:|:---:|
| 0 | Laboratory | 3 | 3 |
| 1 | APEX 26.1 | 2 | 5 |
| 2 | APEXlang | 3 | 8 |
| 3 | Oracle 26ai | 4 | 12 |
| 4 | Analyst | 2 | 14 |
| 5 | باقي الأدوار | 5 | 19 |
| 6 | Purchase Requisition | 12 | 31 |
| 7 | Hardening | 4 | 35 |
| 8 | Advanced AI | 5 | 40 |

**40 أسبوعاً** عند 10–15 ساعة أسبوعياً ≈ **9–10 أشهر**.

---

## 18. نقاط التوقف

**لا يجب أن تشعر أن عليك إكمال الـ40 أسبوعاً لتحصل على قيمة.**

| بعد | ماذا تملك |
|---|---|
| **Phase 3** | قوة تقنية في APEX 26.1 · APEXlang · Oracle 26ai · PL/SQL |
| **Phase 6** | ⭐ **المستوى المستهدف** — pipeline كامل + مشروع حقيقي |
| **Phase 7** | جاهزية إنتاجية |
| **Phase 8** | تخصّص في AI المتقدّم |

---

## 19. معايير التخرج

لستَ Advanced لأنك «أنهيت الخطة». بل لأنك تستطيع:

```
[ ] تحويل فكرة غامضة إلى Requirements
[ ] بناء Acceptance Criteria
[ ] تصميم ERD قابل للتنفيذ
[ ] تصميم APEX architecture
[ ] قراءة APEXlang
[ ] تعديل APEXlang
[ ] تشغيل export → validate → import
[ ] استخدام AI Agent بأمان
[ ] كتابة Role Contract
[ ] تصميم Agent tools
[ ] مراجعة AI-generated code
[ ] اكتشاف hallucinations
[ ] تطبيق security review
[ ] تطبيق performance review
[ ] استخدام Git كـ source of truth
[ ] بناء evaluation dataset للـ prompts
[ ] معرفة متى لا تستخدم Multi-Agent
[ ] معرفة متى لا تستخدم AI أصلاً
```

**والأهم:**

> ### أن تستطيع قول «لا» للـAI عندما يكون استخدامه أسوأ من الحل التقليدي.
> ### هذه مهارة Engineering، وليست Prompt Engineering.

---

## 20. سجل المخاطر

| # | المخاطرة | الاحتمال | الأثر | التخفيف |
|---|---|:---:|:---:|---|
| 1 | الاستيراد يمحو عملاً غير مُودَع | عالٍ | حرج | `git commit` قبل كل import — بلا استثناء |
| 2 | الـAI يخترع internal IDs في `.apx` | عالٍ | حرج | Export-First + `validate.sh` قبل الاستيراد |
| 3 | استيرادان متوازيان لنفس التطبيق | متوسط | حرج | Working Copy لكل مسار عمل |
| 4 | نفاد الذاكرة على 26ai Free | متوسط | عالٍ | احترام سقف ~548 MB · تأجيل Vector إلى بيئة أخرى |
| 5 | تخطّي الـpatch → أعطال APEXlang صامتة | متوسط | عالٍ | إلزامي في Phase 0 + تحقق بـ`apex_release` |
| 6 | ترقية SQLcl إلى 26.2 | متوسط | متوسط | مثبَّت في `REFERENCES.md` مع السبب |
| 7 | تجاوز بوابة بشرية «لتوفير الوقت» | عالٍ | عالٍ | `release.sh` يرفض بلا تقرير PASS |
| 8 | زحف النطاق في Phase 6 | عالٍ | متوسط | كل مخرَج يتتبع `REQ-nnn` أو يُرفض |
| 9 | فقدان الزخم في مشروع 40 أسبوعاً | عالٍ | عالٍ | `STATE.md` + نقاط التوقف في §18 |
| 10 | مراجعة `git diff` سطحية | عالٍ | عالٍ | دفعات صغيرة · Adversary مستقل |

---

## 21. الخطوة التالية

```
افتح STATE.md  →  الخطوة 1: جرد البيئة
سجّل الناتج في docs/00-input/environment-audit.md
لا تثبّت شيئاً قبل ذلك
```
