# Dashboard Redesign Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Redesign Saher's dashboard.html with clean minimal dark UI, add emergency contacts feature, and update backend to support multiple emergency contacts with SMS + call.

**Architecture:** Single-file HTML dashboard served by Flask. Backend changes limited to `config.py` (add emergency_contacts field), `alarm/gsm_alarm.py` (iterate over contacts), and `alarm/alarm_manager.py` (pass contacts). No new API endpoints — contacts managed through existing `/api/settings`.

**Tech Stack:** HTML/CSS/vanilla JS (dashboard), Python/Flask (backend), pyserial (GSM)

---

### Task 1: Add emergency_contacts to Config

**Files:**
- Modify: `config.py`

- [ ] **Step 1: Add emergency_contacts field to Config dataclass**

In `config.py`, add this field after `driver_name`:

```python
emergency_contacts: list = field(default_factory=list)  # [{"name": "...", "phone": "+20..."}]
```

- [ ] **Step 2: Fix Config.update() to handle list fields**

The current `update()` method uses `expected_type(value)` which fails for lists. In `config.py`, replace the `update` method:

```python
def update(self, updates: dict):
    for key, value in updates.items():
        if key.startswith("_"):
            continue
        if hasattr(self, key):
            expected_type = type(getattr(self, key))
            if expected_type == list:
                setattr(self, key, value)
            else:
                setattr(self, key, expected_type(value))
    self.save()
```

- [ ] **Step 3: Verify config loads and saves correctly**

Run on the Pi (or locally):
```bash
cd /home/abdo/drowsiness-detector
source venv/bin/activate
python -c "
from config import Config
c = Config()
c.emergency_contacts = [{'name': 'Test', 'phone': '+201234567890'}]
print('contacts:', c.emergency_contacts)
print('type:', type(c.emergency_contacts))
"
```
Expected: prints the contacts list.

- [ ] **Step 4: Commit**

```bash
git add config.py
git commit -m "feat: add emergency_contacts field to Config"
```

---

### Task 2: Update GsmAlarm to support multiple contacts

**Files:**
- Modify: `alarm/gsm_alarm.py`
- Modify: `alarm/alarm_manager.py`

- [ ] **Step 1: Change GsmAlarm constructor to accept contacts list**

In `alarm/gsm_alarm.py`, replace the `__init__` signature and add the contacts field. Change line 19:

```python
class GsmAlarm:
    def __init__(self, port: str, baud: int, contacts: list, driver_name: str):
        self._port = port
        self._baud = baud
        self._contacts = contacts  # [{"name": "...", "phone": "+20..."}]
        self._driver_name = driver_name
```

Remove `self._phone_number = phone_number` — it's replaced by `self._contacts`.

- [ ] **Step 2: Update _do_alert to iterate over contacts**

Replace the `_do_alert` method in `alarm/gsm_alarm.py`:

```python
def _do_alert(self, photo_path: str):
    if not self._ser:
        log.warning("GSM serial not available, skipping alert")
        self._busy = False
        return

    with self._lock:
        for contact in self._contacts:
            phone = contact.get("phone", "")
            name = contact.get("name", "")
            if not phone:
                continue
            log.info(f"Alerting contact: {name} ({phone})")
            try:
                self._send_sms_to(phone)
            except Exception as e:
                log.error(f"SMS to {phone} failed: {e}")
            self._reset_module()
            try:
                self._make_call_to(phone)
            except Exception as e:
                log.error(f"Call to {phone} failed: {e}")
            self._reset_module()

    self._last_alert_time = time.time()
    self._busy = False
```

- [ ] **Step 3: Rename _send_sms and _make_call to accept phone parameter**

Replace `_send_sms` with `_send_sms_to` that takes a phone parameter. In `alarm/gsm_alarm.py`, change the method signature and all references to `self._phone_number`:

```python
def _send_sms_to(self, phone: str):
    msg = f"تنبيه: السائق {self._driver_name} يغلبه النعاس، رجاء اتصل عليه واطلب منه الراحه"
    if len(msg) > 70:
        msg = msg[:70]
    log.info(f"Sending SMS to {phone}")

    self._send_at("AT+CMGF=0", 1)
    pdu = self._build_pdu(phone, msg)
    pdu_len = (len(pdu) - 2) // 2

    self._ser.reset_input_buffer()
    self._ser.write(f"AT+CMGS={pdu_len}\r".encode())

    deadline = time.monotonic() + 5
    got_prompt = False
    while time.monotonic() < deadline:
        if self._ser.in_waiting:
            data = self._ser.read(self._ser.in_waiting).decode(errors="replace")
            if ">" in data:
                got_prompt = True
                break
            if "ERROR" in data:
                log.error(f"CMGS rejected: {data}")
                return
        time.sleep(0.1)

    if not got_prompt:
        log.error("No '>' prompt from CMGS, aborting SMS")
        self._ser.write(b"\x1b")
        time.sleep(0.5)
        return

    self._ser.write((pdu + "\x1a").encode())

    response = ""
    deadline = time.monotonic() + 15
    while time.monotonic() < deadline:
        if self._ser.in_waiting:
            response += self._ser.read(self._ser.in_waiting).decode(errors="replace")
            if "+CMGS:" in response or "ERROR" in response:
                break
        time.sleep(0.2)

    if "+CMGS:" in response:
        log.info(f"SMS sent successfully: {response.strip()}")
    else:
        log.error(f"SMS send failed: {response.strip()}")
```

Replace `_make_call` with `_make_call_to`:

```python
def _make_call_to(self, phone: str, duration: int = 15, retries: int = 2):
    _CALL_ERRORS = ("ERROR", "NO CARRIER", "NO ANSWER", "BUSY", "NO DIALTONE")

    for attempt in range(retries + 1):
        log.info(f"Calling {phone} (attempt {attempt + 1}/{retries + 1})")
        resp = self._send_at(f"ATD{phone};", 10)
        log.info(f"Call response: {resp}")

        if not any(e in resp for e in _CALL_ERRORS):
            time.sleep(duration)
            hangup = self._send_at("ATH", 2)
            log.info(f"Call completed. Hangup: {hangup}")
            return

        log.warning(f"Call attempt {attempt + 1} failed: {resp}")
        if attempt < retries:
            time.sleep(3)
            self._reset_module()

    log.error(f"Call failed after {retries + 1} attempts")
```

- [ ] **Step 4: Update AlarmManager to pass contacts**

In `alarm/alarm_manager.py`, change the GsmAlarm constructor call (line 17-19):

```python
if config.gsm_enabled:
    self._gsm = GsmAlarm(
        config.gsm_port, config.gsm_baud,
        config.emergency_contacts, config.driver_name,
    )
```

- [ ] **Step 5: Commit**

```bash
git add alarm/gsm_alarm.py alarm/alarm_manager.py
git commit -m "feat: GSM alarm supports multiple emergency contacts"
```

---

### Task 3: Redesign dashboard.html — CSS and structure

**Files:**
- Modify: `dashboard.html`

This is the main task. The entire `dashboard.html` file will be rewritten. Due to the size, this task covers the CSS and HTML structure. Task 4 covers the JavaScript.

- [ ] **Step 1: Write the complete redesigned dashboard.html**

Replace the entire contents of `dashboard.html` with the new design. The file is large, so it will be written as a complete replacement using the Write tool.

The new file must include:
- CSS variables with the new color palette (`--bg: #111116`, `--surface: #1c1c22`, etc.)
- All 4 tab panels: `tab-live`, `tab-sessions`, `tab-controls`, `tab-settings`
- Live tab: top bar with ساهر title + status badge, video stream (large), 3 stat cards (EAR/MAR/yawns), eye state card with progress bar
- Sessions tab: session list view + session detail view with colored event borders
- Controls tab: alarm test (toggle + slider + button), reset counters, daily stats table
- Settings tab: driver info, emergency contacts section (contact list + add button), detection settings, EAR calibration, alarm settings, GSM status, save button
- Add/edit contact modal (hidden by default)
- Bottom tab bar with 4 tabs (SVG icons + Arabic labels)
- Toast notification element
- All alarm state styling (warning orange, critical red with animations)
- RTL direction, safe-area padding, max-width 480px responsive

Key CSS details:
- `direction: rtl` on `html`
- Tab bar: `position: fixed; bottom: 0; height: 56px`
- Cards: `background: var(--surface); border-radius: 14px; border: 1px solid var(--border)`
- Stats: `font-variant-numeric: tabular-nums; direction: ltr; text-align: left` for numeric values
- Emergency section: `border: 1px solid rgba(255,59,48,0.2)` (red tint border)
- Blink animation: `@keyframes blink { 0%,100% { opacity:1 } 50% { opacity:0.3 } }`
- Modal: fixed overlay with `background: rgba(0,0,0,0.7)`

- [ ] **Step 2: Verify the HTML is valid**

Open the file in a browser locally to check for rendering issues. No server needed for a static check — just open the file directly. Verify:
- All 4 tabs switch correctly
- RTL layout is correct
- Contact modal opens/closes
- No broken layout or missing elements

---

### Task 4: Redesign dashboard.html — JavaScript

**Files:**
- Modify: `dashboard.html` (script section)

All JS goes inside a single `<script>` block at the end of the file, within an IIFE.

- [ ] **Step 1: Write tab switching logic**

```javascript
(function() {
  var tabs = document.querySelectorAll('.tab');
  var panels = document.querySelectorAll('.panel');
  tabs.forEach(function(tab) {
    tab.addEventListener('click', function() {
      tabs.forEach(function(t) { t.classList.remove('active'); });
      panels.forEach(function(p) { p.classList.remove('active'); });
      tab.classList.add('active');
      document.getElementById('tab-' + tab.dataset.tab).classList.add('active');
      if (tab.dataset.tab === 'settings') loadSettings();
      if (tab.dataset.tab === 'sessions') loadSessions();
      if (tab.dataset.tab === 'controls') loadDailyStats();
    });
  });
```

- [ ] **Step 2: Write status poller with alarm state UI updates**

```javascript
  var prevLevel = 'none';
  setInterval(function() {
    fetch('/api/status').then(function(r) { return r.json(); }).then(function(d) {
      document.getElementById('v-ear').textContent = d.ear.toFixed(3);
      document.getElementById('v-mar').textContent = d.mar.toFixed(3);
      document.getElementById('v-yawn').textContent = d.yawn_count;

      // Status badge
      var badge = document.getElementById('status-badge');
      var dot = document.getElementById('status-dot');
      var label = document.getElementById('status-label');
      badge.className = 'status-badge';
      if (d.alarm_level === 'critical') {
        badge.classList.add('status-critical');
        dot.className = 'status-dot dot-blink-fast';
        label.textContent = 'خطر!';
      } else if (d.alarm_level === 'warning') {
        badge.classList.add('status-warning');
        dot.className = 'status-dot dot-blink';
        label.textContent = 'نعسان';
      } else {
        badge.classList.add('status-ok');
        dot.className = 'status-dot dot-ok';
        label.textContent = 'مستيقظ';
      }

      // Eye state
      var eyeEl = document.getElementById('v-eye-state');
      var stateMap = { awake: 'مستيقظ', drowsy: 'نعسان', microsleep: 'نوم مجهري' };
      eyeEl.textContent = stateMap[d.eye_state] || d.eye_state;
      eyeEl.className = 'eye-state-value state-' + (d.alarm_level || 'none');

      // No face overlay
      document.getElementById('no-face').style.display = d.face_detected ? 'none' : 'flex';

      // Video border color
      var videoWrap = document.getElementById('video-wrap');
      videoWrap.className = 'video-wrap';
      if (d.alarm_level === 'critical') videoWrap.classList.add('video-critical');
      else if (d.alarm_level === 'warning') videoWrap.classList.add('video-warning');

      // Web Audio alarm
      if (d.alarm_level !== prevLevel) {
        prevLevel = d.alarm_level;
        if (d.alarm_level === 'none') stopAlarmSound();
        else startAlarmSound(d.alarm_level);
      }
    }).catch(function() {});
  }, 500);
```

- [ ] **Step 3: Write Web Audio alarm functions**

Same as current implementation:

```javascript
  var audioCtx = null;
  var alarmInterval = null;

  function ensureAudioCtx() {
    if (!audioCtx) audioCtx = new (window.AudioContext || window.webkitAudioContext)();
    if (audioCtx.state === 'suspended') audioCtx.resume();
  }

  function playBeep(freq, duration) {
    ensureAudioCtx();
    var osc = audioCtx.createOscillator();
    var gain = audioCtx.createGain();
    osc.connect(gain); gain.connect(audioCtx.destination);
    osc.frequency.value = freq; osc.type = 'square';
    gain.gain.value = 0.15;
    gain.gain.setValueAtTime(0.15, audioCtx.currentTime);
    gain.gain.exponentialRampToValueAtTime(0.01, audioCtx.currentTime + duration);
    osc.start(); osc.stop(audioCtx.currentTime + duration);
  }

  function startAlarmSound(level) {
    stopAlarmSound();
    if (level === 'warning') {
      playBeep(800, 0.3);
      alarmInterval = setInterval(function() { playBeep(800, 0.3); }, 1500);
    } else if (level === 'critical') {
      var high = true;
      function critBeep() { playBeep(high ? 1200 : 900, 0.15); high = !high; }
      critBeep();
      alarmInterval = setInterval(critBeep, 300);
    }
  }

  function stopAlarmSound() {
    if (alarmInterval) { clearInterval(alarmInterval); alarmInterval = null; }
  }

  document.addEventListener('click', function() { ensureAudioCtx(); }, { once: true });
```

- [ ] **Step 4: Write settings load/save with emergency contacts CRUD**

```javascript
  var currentContacts = [];

  window.loadSettings = function() {
    fetch('/api/settings').then(function(r) { return r.json(); }).then(function(cfg) {
      document.querySelectorAll('#settings-form [data-key]').forEach(function(el) {
        if (cfg[el.dataset.key] !== undefined) el.value = cfg[el.dataset.key];
      });
      currentContacts = cfg.emergency_contacts || [];
      renderContacts();
    }).catch(function() {});
  };

  window.saveSettings = function() {
    var inputs = document.querySelectorAll('#settings-form [data-key]');
    var updates = {};
    inputs.forEach(function(el) {
      updates[el.dataset.key] = el.type === 'number' ? Number(el.value) : el.value;
    });
    updates.emergency_contacts = currentContacts;
    fetch('/api/settings', {
      method: 'PUT',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify(updates)
    }).then(function(r) {
      if (r.ok) showToast('تم حفظ الإعدادات');
      else showToast('فشل الحفظ', 'var(--critical)');
    }).catch(function() { showToast('خطأ في الشبكة', 'var(--critical)'); });
  };

  function renderContacts() {
    var container = document.getElementById('contacts-list');
    var html = '';
    currentContacts.forEach(function(c, i) {
      var letter = (c.name || '?')[0];
      html += '<div class="contact-item">'
        + '<div class="contact-info">'
        + '<div class="contact-avatar">' + letter + '</div>'
        + '<div><div class="contact-name">' + c.name + '</div>'
        + '<div class="contact-phone">' + c.phone + '</div></div>'
        + '</div>'
        + '<div class="contact-actions">'
        + '<button class="icon-btn" onclick="editContact(' + i + ')">✏️</button>'
        + '<button class="icon-btn icon-btn-danger" onclick="deleteContact(' + i + ')">🗑</button>'
        + '</div></div>';
    });
    container.innerHTML = html;
  }

  window.showAddContact = function() {
    document.getElementById('modal-title').textContent = 'إضافة جهة اتصال';
    document.getElementById('contact-name-input').value = '';
    document.getElementById('contact-phone-input').value = '';
    document.getElementById('contact-modal').dataset.editIndex = '-1';
    document.getElementById('contact-modal').style.display = 'flex';
  };

  window.editContact = function(i) {
    var c = currentContacts[i];
    document.getElementById('modal-title').textContent = 'تعديل جهة اتصال';
    document.getElementById('contact-name-input').value = c.name;
    document.getElementById('contact-phone-input').value = c.phone;
    document.getElementById('contact-modal').dataset.editIndex = i;
    document.getElementById('contact-modal').style.display = 'flex';
  };

  window.saveContact = function() {
    var name = document.getElementById('contact-name-input').value.trim();
    var phone = document.getElementById('contact-phone-input').value.trim();
    if (!name || !phone) return;
    var idx = parseInt(document.getElementById('contact-modal').dataset.editIndex);
    if (idx >= 0) {
      currentContacts[idx] = { name: name, phone: phone };
    } else {
      currentContacts.push({ name: name, phone: phone });
    }
    renderContacts();
    closeModal();
  };

  window.deleteContact = function(i) {
    if (!confirm('حذف ' + currentContacts[i].name + '?')) return;
    currentContacts.splice(i, 1);
    renderContacts();
  };

  window.closeModal = function() {
    document.getElementById('contact-modal').style.display = 'none';
  };
```

- [ ] **Step 5: Write sessions, controls, calibration, and toast functions**

Sessions:
```javascript
  window.loadSessions = function() {
    document.getElementById('session-detail').style.display = 'none';
    document.getElementById('sessions-list').style.display = 'block';
    fetch('/api/sessions').then(function(r) { return r.json(); }).then(function(list) {
      var html = '';
      if (!list.length) html = '<p class="empty-text">لا توجد جلسات</p>';
      list.forEach(function(s) {
        html += '<div class="session-card" onclick="loadEvents(' + s.id + ')">'
          + '<div class="session-header"><span class="session-title">جلسة #' + s.id + '</span>'
          + '<span class="session-date">' + (s.started_at || '') + '</span></div>'
          + '<div class="session-dots">'
          + '<span class="dot-stat"><span class="dot dot-warning"></span>' + (s.drowsy_count || 0) + '</span>'
          + '<span class="dot-stat"><span class="dot dot-critical"></span>' + (s.microsleep_count || 0) + '</span>'
          + '<span class="dot-stat"><span class="dot dot-accent"></span>' + (s.yawn_count || 0) + '</span>'
          + '</div></div>';
      });
      document.getElementById('sessions-list').innerHTML = html;
    }).catch(function() {});
  };

  window.loadEvents = function(id) {
    document.getElementById('sessions-list').style.display = 'none';
    document.getElementById('session-detail').style.display = 'block';
    fetch('/api/sessions/' + id + '/events').then(function(r) { return r.json(); }).then(function(events) {
      var html = '<h3 class="detail-title">جلسة #' + id + '</h3>';
      if (!events.length) html += '<p class="empty-text">لا توجد أحداث</p>';
      events.forEach(function(e) {
        var cls = 'event-item event-' + (e.event_type || 'other');
        var typeMap = { drowsy: 'نعاس', microsleep: 'نوم مجهري', yawn: 'تثاؤب' };
        html += '<div class="' + cls + '">'
          + '<div class="event-header"><span class="event-type">' + (typeMap[e.event_type] || e.event_type) + '</span>'
          + '<span class="event-time">' + (e.timestamp || '') + '</span></div>'
          + '</div>';
      });
      document.getElementById('session-events').innerHTML = html;
    }).catch(function() {});
  };

  window.showSessionList = function() {
    document.getElementById('session-detail').style.display = 'none';
    document.getElementById('sessions-list').style.display = 'block';
  };
```

Controls:
```javascript
  var testLevel = 'warning';
  window.setTestLevel = function(btn, level) {
    testLevel = level;
    document.querySelectorAll('.toggle-btn').forEach(function(b) { b.classList.remove('active'); });
    btn.classList.add('active');
  };

  window.testAlarm = function() {
    var dur = document.getElementById('test-duration').value;
    fetch('/api/control/alarm-test', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ level: testLevel, duration: Number(dur) })
    }).then(function(r) {
      if (r.ok) showToast('تم تشغيل المنبه');
    }).catch(function() { showToast('خطأ في الشبكة', 'var(--critical)'); });
  };

  window.resetCounters = function() {
    if (!confirm('إعادة تعيين كل العدادات؟')) return;
    fetch('/api/control/reset-counters', { method: 'POST' }).then(function(r) {
      if (r.ok) showToast('تم إعادة التعيين');
    }).catch(function() {});
  };

  window.loadDailyStats = function() {
    fetch('/api/stats/daily').then(function(r) { return r.json(); }).then(function(stats) {
      var html = '';
      if (!stats.length) html = '<tr><td colspan="4" class="empty-text">لا توجد بيانات</td></tr>';
      stats.forEach(function(s) {
        html += '<tr><td>' + s.date + '</td><td class="td-warning">' + (s.drowsy_count || 0)
          + '</td><td class="td-critical">' + (s.microsleep_count || 0)
          + '</td><td>' + (s.yawn_count || 0) + '</td></tr>';
      });
      document.getElementById('stats-body').innerHTML = html;
    }).catch(function() {});
  };
```

Calibration (same logic as current):
```javascript
  var calibRunning = false;
  window.startCalibration = function() {
    if (calibRunning) return;
    calibRunning = true;
    var samples = [];
    var duration = 5000;
    var start = Date.now();
    var btn = document.getElementById('calib-btn');
    var status = document.getElementById('calib-status');
    var progress = document.getElementById('calib-progress');
    var earDisplay = document.getElementById('calib-ear');
    btn.disabled = true;
    btn.textContent = 'جاري القياس...';
    status.textContent = 'أبقِ عينيك مفتوحتين طبيعياً';
    status.style.color = 'var(--accent)';

    var timer = setInterval(function() {
      var elapsed = Date.now() - start;
      var pct = Math.min(100, (elapsed / duration) * 100);
      progress.style.width = pct + '%';

      fetch('/api/status').then(function(r) { return r.json(); }).then(function(d) {
        if (d.face_detected && d.ear > 0.05) {
          samples.push(d.ear);
          earDisplay.textContent = d.ear.toFixed(3);
        } else {
          status.textContent = 'لا يوجد وجه — انظر للكاميرا';
          status.style.color = 'var(--warning)';
        }
      }).catch(function() {});

      if (elapsed >= duration) {
        clearInterval(timer);
        progress.style.width = '100%';
        calibRunning = false;
        btn.disabled = false;
        btn.textContent = 'بدء المعايرة';

        if (samples.length < 5) {
          status.textContent = 'عينات غير كافية. حاول مجدداً.';
          status.style.color = 'var(--critical)';
          earDisplay.textContent = '—';
          return;
        }

        samples.sort(function(a, b) { return a - b; });
        var trim = Math.max(1, Math.floor(samples.length * 0.1));
        var trimmed = samples.slice(trim, samples.length - trim);
        var avg = trimmed.reduce(function(s, v) { return s + v; }, 0) / trimmed.length;
        var threshold = Math.round(avg * 0.7 * 100) / 100;

        earDisplay.textContent = avg.toFixed(3) + ' → ' + threshold.toFixed(2);
        status.textContent = 'تم ضبط الحد إلى ' + threshold.toFixed(2);
        status.style.color = 'var(--ok)';

        var input = document.querySelector('[data-key="ear_threshold"]');
        if (input) input.value = threshold;
        fetch('/api/settings', {
          method: 'PUT',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ ear_threshold: threshold })
        }).then(function(r) {
          if (r.ok) showToast('تم معايرة حد EAR إلى ' + threshold.toFixed(2));
        }).catch(function() {});
      }
    }, 200);
  };
```

Toast and video retry:
```javascript
  window.showToast = function(msg, color) {
    var t = document.getElementById('toast');
    t.textContent = msg;
    t.style.color = color || 'var(--ok)';
    t.classList.add('show');
    setTimeout(function() { t.classList.remove('show'); }, 2500);
  };

  var vid = document.getElementById('video-stream');
  vid.onerror = function() {
    setTimeout(function() { vid.src = '/api/stream?' + Date.now(); }, 3000);
  };
})();
```

- [ ] **Step 6: Commit**

```bash
git add dashboard.html
git commit -m "feat: redesign dashboard with clean minimal UI and emergency contacts"
```

---

### Task 5: Deploy to Raspberry Pi and verify

**Files:**
- No file changes — deployment and testing only

- [ ] **Step 1: Copy modified files to Pi**

```bash
sshpass -p '1234' scp -o StrictHostKeyChecking=no \
  config.py alarm/gsm_alarm.py alarm/alarm_manager.py dashboard.html \
  abdo@192.168.100.168:/home/abdo/drowsiness-detector/
```

Note: `alarm_manager.py` and `gsm_alarm.py` go into the `alarm/` subdirectory:
```bash
sshpass -p '1234' scp -o StrictHostKeyChecking=no \
  alarm/alarm_manager.py alarm/gsm_alarm.py \
  abdo@192.168.100.168:/home/abdo/drowsiness-detector/alarm/
sshpass -p '1234' scp -o StrictHostKeyChecking=no \
  config.py dashboard.html \
  abdo@192.168.100.168:/home/abdo/drowsiness-detector/
```

- [ ] **Step 2: Restart the application on the Pi**

```bash
sshpass -p '1234' ssh -o StrictHostKeyChecking=no abdo@192.168.100.168 \
  'sudo killall -9 python3 2>/dev/null; sleep 2; cd /home/abdo/drowsiness-detector && source venv/bin/activate && nohup python main.py > /tmp/saher.log 2>&1 &'
```

- [ ] **Step 3: Verify dashboard loads**

Wait 5 seconds, then check:
```bash
sleep 5
sshpass -p '1234' ssh -o StrictHostKeyChecking=no abdo@192.168.100.168 'tail -10 /tmp/saher.log'
```

Open `http://192.168.100.168:5000/` in browser. Verify:
- All 4 tabs render correctly
- Live stream shows video
- Stats update every 500ms
- Settings tab shows emergency contacts section
- Adding/removing contacts works
- Saving settings persists contacts

- [ ] **Step 4: Commit deployment verification**

```bash
git add -A
git commit -m "chore: verify deployment to Pi"
```
