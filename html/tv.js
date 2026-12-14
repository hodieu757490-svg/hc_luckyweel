(() => {
    const SLOT_HEIGHT = 240; // 720 / 3 visible cards per column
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

    const tvRoot = document.getElementById('tv-root');
    const brandTopEl = document.getElementById('brand-top');
    const brandBottomEl = document.getElementById('brand-bottom');
    const keyBadgeEl = document.getElementById('key-badge');
    const actionLabelEl = document.getElementById('action-label');
    const spinnerNameEl = document.getElementById('spinner-name');

    const tracks = [
        document.getElementById('reel-track-0'),
        document.getElementById('reel-track-1'),
        document.getElementById('reel-track-2'),
    ];

    let rewardPool = [];
    // Keeps track of the currently visible 3 cards [top, middle, bottom] per column
    let currentColumns = [[], [], []];
    let activeAnimations = [null, null, null];
    let lastStartedSpinId = 0;

    function escapeHtml(str) {
        return String(str || '')
            .replace(/&/g, '&amp;')
            .replace(/</g, '&lt;')
            .replace(/>/g, '&gt;')
            .replace(/"/g, '&quot;');
    }

    // Deterministic PRNG so all players watching the TV see identical filler cards
    function mulberry32(seed) {
        let a = seed >>> 0;
        return function () {
            a |= 0;
            a = (a + 0x6d2b79f5) | 0;
            let t = Math.imul(a ^ (a >>> 15), 1 | a);
            t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
            return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
        };
    }

    function createCardHtml(reward, isWinner) {
        const rarity = reward.rarity || 'common';
        const tickCount = RARITY_TICKS[rarity] || 1;
        const ticksHtml = '<span class="r-tick"></span>'.repeat(tickCount);
        const imgSrc = reward.image || FALLBACK_SVG;
        const subHtml = reward.sublabel
            ? `<span class="card-subname">${escapeHtml(reward.sublabel)}</span>`
            : '';

        return `
            <div class="slot-cell">
                <div class="reward-card rarity-${escapeHtml(rarity)} ${isWinner ? 'winner-active' : ''}">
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
            </div>
        `;
    }

    function renderIdleColumns(lastResults) {
        if (!rewardPool.length) return;

        for (let col = 0; col < 3; col++) {
            const items = [];
            for (let row = 0; row < 3; row++) {
                let idx;
                if (row === 1 && lastResults && lastResults[col]) {
                    idx = (lastResults[col] - 1) % rewardPool.length;
                } else {
                    idx = (col * 3 + row) % rewardPool.length;
                }
                items.push(rewardPool[Math.max(0, idx)]);
            }
            currentColumns[col] = items;

            const track = tracks[col];
            track.style.filter = 'none';
            track.style.transform = 'translate3d(0, 0, 0)';
            track.innerHTML = items.map((r) => createCardHtml(r, false)).join('');
        }
    }

    function applyBranding(branding) {
        if (!branding) return;
        if (branding.titleTop) brandTopEl.textContent = branding.titleTop;
        if (branding.titleBottom) brandBottomEl.textContent = branding.titleBottom;
        if (branding.keyLabel) keyBadgeEl.textContent = branding.keyLabel;
        if (branding.actionLabel) actionLabelEl.textContent = branding.actionLabel;
    }

    // Silky Forza-style curve: smooth launch -> fast multi-round spin -> long suspenseful decel -> crisp settle
    function easeForzaSpin(t) {
        if (t <= 0) return 0;
        if (t >= 1) return 1;

        // Subtle ramp-up in first 8% then smooth quintic deceleration
        if (t < 0.08) {
            const k = t / 0.08;
            return 0.045 * (k * k);
        }
        const u = (t - 0.08) / 0.92;
        const decel = 1 - Math.pow(1 - u, 4.6);
        return 0.045 + 0.955 * decel;
    }

    function spinColumn(colIndex, winReward, durationMs, rand, elapsedOffsetMs, onDone) {
        if (activeAnimations[colIndex]) {
            cancelAnimationFrame(activeAnimations[colIndex]);
            activeAnimations[colIndex] = null;
        }

        const track = tracks[colIndex];
        // Nhiều vòng quay hơn hẳn: Cột 1 = 56 thẻ, Cột 2 = 78 thẻ, Cột 3 = 102 thẻ
        const cardCounts = [56, 78, 102];
        const totalCards = cardCounts[colIndex] || (56 + colIndex * 22);

        const pickRandom = () => rewardPool[Math.floor(rand() * rewardPool.length)];

        // Build strip from top (index 0 = landing top) to bottom (index N-1 = current bottom)
        // As translateY goes from -(totalCards - 3)*SLOT_HEIGHT -> 0, cards move DOWNWARD (top -> bottom)
        const strip = new Array(totalCards);
        strip[0] = pickRandom();          // Final top card
        strip[1] = winReward;             // Final MIDDLE card (WINNING PAYLINE)
        strip[2] = pickRandom();          // Final bottom card

        for (let i = 3; i < totalCards - 3; i++) {
            strip[i] = pickRandom();
        }

        const prev = currentColumns[colIndex];
        strip[totalCards - 3] = prev[0] || pickRandom();
        strip[totalCards - 2] = prev[1] || pickRandom();
        strip[totalCards - 1] = prev[2] || pickRandom();

        track.innerHTML = strip.map((r) => createCardHtml(r, false)).join('');

        const startY = -((totalCards - 3) * SLOT_HEIGHT);
        const endY = 0;
        const distance = endY - startY;

        track.style.transform = `translate3d(0, ${startY}px, 0)`;

        const startTime = performance.now() - Math.max(0, elapsedOffsetMs || 0);

        function step(now) {
            const elapsed = now - startTime;
            const progress = Math.min(1, elapsed / durationMs);
            const eased = easeForzaSpin(progress);

            // Slight micro-settle bounce in the final 4% (max 7px overshoot) for a heavy mechanical lock feel
            let settleOffset = 0;
            if (progress > 0.94 && progress < 1) {
                const s = (progress - 0.94) / 0.06;
                settleOffset = Math.sin(s * Math.PI) * 7;
            }

            const currentY = startY + distance * eased + settleOffset;
            track.style.transform = `translate3d(0, ${currentY.toFixed(2)}px, 0)`;

            if (progress < 1) {
                activeAnimations[colIndex] = requestAnimationFrame(step);
            } else {
                activeAnimations[colIndex] = null;
                track.style.transform = 'translate3d(0, 0, 0)';

                // Highlight the winning middle card (index 1)
                const cards = track.querySelectorAll('.reward-card');
                if (cards[1]) {
                    cards[1].classList.add('winner-active');
                }

                // Remember landed 3 cards for the next spin
                currentColumns[colIndex] = [strip[0], strip[1], strip[2]];
                if (onDone) onDone();
            }
        }

        activeAnimations[colIndex] = requestAnimationFrame(step);
    }

    function startSpin(spinData, elapsedOffsetMs = 0) {
        if (!spinData || !spinData.rewards || spinData.rewards.length < 3) return;
        if (spinData.spinId && spinData.spinId === lastStartedSpinId) return;
        lastStartedSpinId = spinData.spinId || (lastStartedSpinId + 1);

        if (!rewardPool.length) {
            rewardPool = spinData.rewards.slice();
        }

        if (spinnerNameEl) {
            spinnerNameEl.textContent = spinData.spinnerName || 'PLAYER';
        }

        tvRoot.classList.add('is-spinning');

        const timings = spinData.stopTimings || [4200, 6000, 7800];
        const rand = mulberry32(spinData.seed || Date.now());
        let finishedCount = 0;

        for (let col = 0; col < 3; col++) {
            const winReward = spinData.rewards[col];
            const duration = timings[col] || 4200 + col * 1800;
            spinColumn(col, winReward, duration, rand, elapsedOffsetMs, () => {
                finishedCount++;
                if (finishedCount === 3) {
                    setTimeout(() => {
                        tvRoot.classList.remove('is-spinning');
                    }, 1200);
                }
            });
        }
    }

    window.addEventListener('message', (event) => {
        const data = event.data;
        if (!data || !data.action) return;

        if (data.action === 'initState' && data.state) {
            applyBranding(data.state.branding);
            if (Array.isArray(data.state.pool) && data.state.pool.length > 0) {
                rewardPool = data.state.pool;
                renderIdleColumns(data.state.lastResults);
            }
            const pendingSpin = data.activeSpin || data.state.activeSpin;
            if (pendingSpin && pendingSpin.spinData) {
                startSpin(pendingSpin.spinData, pendingSpin.elapsedMs || 0);
            }
        } else if (data.action === 'startSpin' && data.spinData) {
            startSpin(data.spinData, data.elapsedMs || 0);
        }
    });
})();
