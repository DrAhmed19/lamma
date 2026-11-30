# سيرفر لمّة على جهاز Oracle المجاني

نفس كود سيرفر Cloudflare (`server/src`) يشتغل على جهاز خاص بـ `workerd` (عبر `wrangler dev`)، بدون حدود Cloudflare اليومية.
Caddy يعطي https تلقائياً على `<IP بشرطات>.sslip.io` (بدون شراء دومين).
كل رفعة على `main`: الـ CI يرفع الكود للجهاز ويعيد تشغيله، وإذا الجهاز شغال الويب والـ APK يروحون عليه (وإلا يبقون على Cloudflare).

## الخطوات (مرة وحدة)

### 1. حساب Oracle
- ادخل oracle.com/cloud/free ← **Start for free**.
- **Home Region**: اختار أقرب وحدة (مثلاً **UAE East (Dubai)** أو **Saudi Arabia West (Jeddah)**). ما تتغير بعدين.
- البطاقة للتحقق بس (Always Free ما يسحب فلوس).

### 2. إنشاء الجهاز
Menu ← Compute ← Instances ← **Create instance**:
- **Image**: Canonical Ubuntu 24.04.
- **Shape**: Ampere ← `VM.Standard.A1.Flex` بـ **2 OCPU و 12 GB** (المجاني لحد 4 و 24).
  إذا طلع «Out of capacity» جرّب بعدين، أو اختار `VM.Standard.E2.1.Micro` (AMD، مجاني هم بس أضعف).
- **Networking**: خلي «Assign a public IPv4 address» مفعّل.
- **SSH keys**: «Generate a key pair for me» ← **Save private key** (ملف `.key`، احتفظ بيه).
- **Show advanced options** ← **Management** ← **Paste cloud-init script**: الصق محتوى `server/selfhost/setup.sh` كامل.
- **Create**. بعد ما يصير RUNNING انسخ **Public IP address**.

### 3. فتح المنافذ 80 و443
صفحة الجهاز ← Primary VNIC ← **Subnet** ← **Security Lists** ← Default Security List ← **Add Ingress Rules**:
- Source CIDR `0.0.0.0/0`، IP Protocol TCP، Destination Port Range `80`.
- ونفسها لـ `443`.

### 4. GitHub
الريبو ← Settings ← Secrets and variables ← Actions ← **New repository secret**:
- `VM_HOST` = الـ Public IP (مثلاً `152.70.10.20`).
- `VM_SSH_KEY` = محتوى ملف المفتاح الخاص كامل (افتحه بالمفكرة وانسخ كلشي، من `-----BEGIN` لحد `-----END ...-----`).

### 5. أول رفعة
بعد 5-10 دقايق من إنشاء الجهاز (setup.sh يخلص) ارفع أي شي على `main` (أو Actions ← Build ← Run workflow).
بالسجل ستطلع «own server: https://....sslip.io»، ومن هنا الويب والـ APK الجديد عليه.

## متابعة
- السجلات: `ssh -i key ubuntu@IP` ثم `journalctl -u lamma -f` (السيرفر) و `journalctl -u caddy -f` (https).
- البيانات (الغرف، الإبلاغات): `/var/lib/lamma`.
- صفحة الإدارة: `https://<IP بشرطات>.sslip.io/admin?key=ADMIN_KEY`.
- التطبيقات القديمة (قبل الرفعة) تبقى على Cloudflare لحد ما تتحدث؛ غرف السيرفرين منفصلة.
