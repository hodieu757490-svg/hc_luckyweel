(() => {
    const RARITY_TICKS = {
        common: 1,
        rare: 2,
        epic: 3,
        legendary: 4,
    };

    const FALLBACK_SVG =
        'data:image/svg+xml;utf8,' +
        encodeURIComponent(
            `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 120 120">
                <rect x="20" y="20" width="80" height="80" rx="14" fill="rgba(255,255,255,0.18)" stroke="white" stroke-width="4"/>
                <path d="M44 60 L56 72 L78 46" fill="none" stroke="white" stroke-width="7" stroke-linecap="round" stroke-linejoin="round"/>
            </svg>`
        );

    const backdrop = document.getElementById('popup-backdrop');
    const titleEl = document.getElementById('win-title');
    const stepsEl = document.getElementById('win-steps');
    const cardSlot = document.getElementById('win-card-slot');
    const btnKeep = document.getElementById('btn-keep');
    const btnSell = document.getElementById('btn-sell');

    let rewards = [];
    let currentIdx = 0;
    let claimedSlots = {};
    let locale = {};
    let busy = false;
    let lastSoundVolume = 0.55;

    // =========================================================
    // FORZA-STYLE WEB AUDIO SOUND ENGINE (KHÔNG CẦN FILE MP3)
    // =========================================================
    let audioCtx = null;
    let spinAudioTimers = [];

    function getAudioCtx() {
        const Ctx = window.AudioContext || window.webkitAudioContext;
        if (!Ctx) return null;
        if (!audioCtx) {
            audioCtx = new Ctx();
        }
        if (audioCtx.state === 'suspended') {
            audioCtx.resume().catch(() => {});
        }
        return audioCtx;
    }

    function clearSpinAudio() {
        for (const id of spinAudioTimers) clearTimeout(id);
        spinAudioTimers = [];
    }

    function playTone(freq, duration, type, volume, freqEnd, delay = 0) {
        const ctx = getAudioCtx();
        if (!ctx) return;
        const now = ctx.currentTime + delay;
        const osc = ctx.createOscillator();
        const gain = ctx.createGain();

        osc.type = type || 'triangle';
        osc.frequency.setValueAtTime(freq, now);
        if (freqEnd && freqEnd !== freq) {
            osc.frequency.exponentialRampToValueAtTime(Math.max(20, freqEnd), now + duration);
        }

        gain.gain.setValueAtTime(0.0001, now);
        gain.gain.linearRampToValueAtTime(Math.max(0.0001, volume), now + 0.006);
        gain.gain.exponentialRampToValueAtTime(0.0001, now + duration);

        osc.connect(gain);
        gain.connect(ctx.destination);
        osc.start(now);
        osc.stop(now + duration + 0.02);
    }

    function playReelTick(volume, pitchBoost = 1) {
        // Tiếng "tạch" cơ học hiện đại khi thẻ trượt qua khung giữa
        playTone(760 * pitchBoost, 0.032, 'triangle', volume * 0.24, 240 * pitchBoost);
        playTone(1450 * pitchBoost, 0.016, 'sine', volume * 0.1, 600 * pitchBoost);
    }

    function playReelLock(colIndex, rarity, volume) {
        const baseNotes = [523.25, 659.25, 783.99]; // C5, E5, G5
        const note = baseNotes[colIndex] || 659.25;

        // Thud nhẹ khi cột khóa vào giữa
        playTone(145, 0.11, 'sine', volume * 0.42, 52);
        // Chuông báo khóa cột
        playTone(note, 0.22, 'triangle', volume * 0.36, note * 1.01, 0.01);
        playTone(note * 1.5, 0.18, 'sine', volume * 0.16, note * 1.5, 0.02);

        if (rarity === 'legendary') {
            playTone(note * 2, 0.3, 'sine', volume * 0.22, note * 2, 0.04);
        }
    }

    function playWinFanfare(wonRewards, volume) {
        const hasLegendary = (wonRewards || []).some((r) => r && r.rarity === 'legendary');
        const hasEpic = (wonRewards || []).some((r) => r && r.rarity === 'epic');

        if (hasLegendary) {
            // Jackpot fanfare rực rỡ
            const notes = [523.25, 659.25, 783.99, 1046.5, 1318.5];
            notes.forEach((n, i) => {
                playTone(n, 0.38, 'triangle', volume * 0.34, n, i * 0.075);
                playTone(n * 0.5, 0.35, 'sine', volume * 0.18, n * 0.5, i * 0.075);
            });
        } else if (hasEpic) {
            const notes = [523.25, 659.25, 783.99, 1046.5];
            notes.forEach((n, i) => {
                playTone(n, 0.3, 'triangle', volume * 0.3, n, i * 0.08);
            });
        } else {
            const notes = [523.25, 659.25, 783.99];
            notes.forEach((n, i) => {
                playTone(n, 0.25, 'triangle', volume * 0.28, n, i * 0.085);
            });
        }
    }

    function playSpinAudio(timings, wonRewards, volume) {
        clearSpinAudio();
        const vol = Math.max(0.05, Math.min(1, Number(volume) || 0.55));
        lastSoundVolume = vol;

        const t1 = (timings && timings[0]) || 2800;
        const t2 = (timings && timings[1]) || 4200;
        const t3 = (timings && timings[2]) || 5600;

        // Âm khởi động vòng quay (whoosh đi lên)
        playTone(210, 0.18, 'sawtooth', vol * 0.16, 620);
        playTone(420, 0.14, 'triangle', vol * 0.22, 880, 0.03);

        // Lên lịch tiếng tick-tick-tick chậm dần đều theo tốc độ cuộn 3 cột
        let t = 70;
        while (t < t3 - 90) {
            const progress = t / t3;
            const pitch = t < t1 ? 1.05 : t < t2 ? 1.0 : 0.94;
            const tickTime = t;
            spinAudioTimers.push(
                setTimeout(() => {
                    playReelTick(vol, pitch);
                }, tickTime)
            );

            // Nhanh lúc đầu (~55ms), giãn dần về cuối (~240ms) tạo cảm giác hồi hộp
            const interval = 55 + Math.pow(progress, 2.35) * 195;
            t += interval;
        }

        // Tiếng khóa từng cột 1 -> 2 -> 3
        const stops = [t1, t2, t3];
        stops.forEach((stopMs, idx) => {
            const rarity = wonRewards && wonRewards[idx] ? wonRewards[idx].rarity : 'common';
            spinAudioTimers.push(
                setTimeout(() => {
                    playReelLock(idx, rarity, vol);
                    if (idx === 2) {
                        setTimeout(() => playWinFanfare(wonRewards, vol), 140);
                    }
                }, stopMs)
            );
        });
    }

    function playActionSound(action) {
        const vol = lastSoundVolume || 0.5;
        if (action === 'sell') {
            // Tiếng bán lấy tiền (double coin chime)
            playTone(987.77, 0.12, 'sine', vol * 0.28, 987.77, 0);
            playTone(1318.51, 0.24, 'sine', vol * 0.32, 1318.51, 0.075);
        } else {
            // Tiếng nhận quà
            playTone(587.33, 0.12, 'triangle', vol * 0.26, 587.33, 0);
            playTone(880.0, 0.22, 'triangle', vol * 0.3, 880.0, 0.065);
        }
    }

    function escapeHtml(str) {
        return String(str || '')
            .replace(/&/g, '&amp;')
            .replace(/</g, '&lt;')
            .replace(/>/g, '&gt;')
            .replace(/"/g, '&quot;');
    }

    function formatNumber(n) {
        return Number(n || 0).toLocaleString('en-US');
    }

    async function postNui(endpoint, payload) {
        const resName = typeof GetParentResourceName === 'function' ? GetParentResourceName() : 'hc_luckyweel';
        const resp = await fetch(`https://${resName}/${endpoint}`, {
            method: 'POST',
            headers: { 'Content-Type': 'application/json; charset=UTF-8' },
            body: JSON.stringify(payload || {}),
        });
        return resp.json();
    }

    function renderCurrent() {
        const reward = rewards[currentIdx];
        if (!reward) {
            closeModal();
            return;
        }

        const baseTitle = locale.popupTitle || 'Reward won';
        titleEl.textContent = `${baseTitle} - ${currentIdx + 1} / ${rewards.length}`;

        if (stepsEl) {
            stepsEl.innerHTML = rewards
                .map((_, i) => {
                    const cls = i < currentIdx ? 'done' : i === currentIdx ? 'active' : '';
                    const text = i < currentIdx ? '✓' : String(i + 1);
                    return `<span class="step-pill ${cls}">${text}</span>`;
                })
                .join('');
        }

        const rarity = reward.rarity || 'common';
        const ticksHtml = '<span class="r-tick"></span>'.repeat(RARITY_TICKS[rarity] || 1);
        const imgSrc = reward.image || FALLBACK_SVG;
        const subHtml = reward.sublabel
            ? `<span class="card-subname">${escapeHtml(reward.sublabel)}</span>`
            : '';

        cardSlot.innerHTML = `
            <div class="popup-card card-enter rarity-${escapeHtml(rarity)}">
                <div class="card-header">
                    <span class="card-category">${escapeHtml(reward.category || 'ITEM')}</span>
                    <div class="rarity-ticks">${ticksHtml}</div>
                </div>
                <div class="card-body">
                    <img class="card-img" src="${escapeHtml(imgSrc)}" onerror="this.onerror=null;this.src='${FALLBACK_SVG}'" alt="" />
                </div>
                <div class="card-footer">
                    <span class="card-name">${escapeHtml(reward.label || 'REWARD')}</span>
                    ${subHtml}
                </div>
            </div>
        `;

        btnKeep.textContent = locale.keepButton || 'Nhận';

        const sellPrice = Number(reward.sellPrice || 0);
        if (sellPrice > 0) {
            const tpl = locale.sellButton || 'Bán +$%s';
            btnSell.textContent = tpl.replace('%s', formatNumber(sellPrice));
            btnSell.classList.remove('hidden');
        } else {
            btnSell.classList.add('hidden');
        }

        btnKeep.disabled = false;
        btnSell.disabled = false;
        busy = false;
    }

    async function handleAction(action) {
        const currentReward = rewards[currentIdx];
        const slotIndex = (currentReward && currentReward.slotIndex) || (currentIdx + 1);
        if (busy || claimedSlots[slotIndex]) return;
        busy = true;
        btnKeep.blur();
        btnSell.blur();
        btnKeep.disabled = true;
        btnSell.disabled = true;

        try {
            const res = await postNui('claimReward', {
                slotIndex,
                action,
            });

            if (res && res.ok) {
                playActionSound(action);
                claimedSlots[slotIndex] = true;
                currentIdx++;
                if (currentIdx >= rewards.length || res.allClaimed) {
                    closeModal();
                } else {
                    renderCurrent();
                }
            } else {
                btnKeep.disabled = false;
                btnSell.disabled = false;
                busy = false;
            }
        } catch (err) {
            btnKeep.disabled = false;
            btnSell.disabled = false;
            busy = false;
        }
    }

    function closeModal() {
        backdrop.classList.add('hidden');
        rewards = [];
        currentIdx = 0;
        claimedSlots = {};
        busy = false;
        postNui('closePopup', {});
    }

    btnKeep.addEventListener('click', () => handleAction('keep'));
    btnSell.addEventListener('click', () => handleAction('sell'));

    window.addEventListener('message', (event) => {
        const data = event.data;
        if (!data || !data.action) return;

        if (data.action === 'playSpinAudio') {
            playSpinAudio(data.timings, data.rewards, data.volume);
        } else if (data.action === 'openWinPopup' && Array.isArray(data.rewards) && data.rewards.length > 0) {
            rewards = data.rewards;
            locale = data.locale || {};
            currentIdx = 0;
            claimedSlots = {};
            backdrop.classList.remove('hidden');
            renderCurrent();
        }
    });
})();
