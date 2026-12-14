Config = {}

Config.TVModel = `prop_huge_display_02`
Config.UseScaleform3D = true
Config.Scaleform = {
    offset = vec3(-4.10, -0.02, 2.55),
    scaleX = 0.338,
    scaleY = 0.192,
    flipFacing = false,
}
Config.TVTxd = 'prop_huge_display_02'
Config.TVTxn = 'script_rt_big_disp'
Config.RenderDistance = 45.0

Config.DuiWidth = 1280
Config.DuiHeight = 720
Config.AutoDetectExistingTVs = false
Config.AutoDetectInteractDistance = 5.0

Config.Screens = {
    {
        id = 'lucky_tv_1',
        label = 'Vòng Quay May Mắn',
        coords = vec4(230.0198, -903.0360, 35.4980, 238.3911),
        spawn = true,
        interactDistance = 9.0,
    },
}
Config.Branding = {
    titleTop = 'CAR',
    titleBottom = 'SPIN',
    keyLabel = 'E',
    actionLabel = 'Spin',
}

Config.SpinKey = 38
Config.EnableTestCommand = true

Config.SpinCost = {
    enabled = false,
    type = 'money',
    account = 'cash',
    item = 'spin_ticket',
    amount = 5000,
}

Config.SpinCooldown = 2 
Config.ReelStopTimings = {
    4200, -- Cột 1 dừng
    6000, -- Cột 2 dừng
    7800, -- Cột 3 dừng
}

Config.Sound = {
    enabled = true,
    volume = 0.55,
    maxDistance = 25.0,
}

-- =========================================================
-- THÔNG BÁO TOÀN SERVER (hc_announce) + ĂN MỪNG + PHÁO HOA KHI TRÚNG ĐỒ HIẾM
-- =========================================================
Config.RareAnnounce = {
    enabled = true,
    useInventoryRarity = true, -- true = lấy đúng trường `rarity` của item trong ox_inventory/data/items.lua (item không có rarity hiếm sẽ KHÔNG thông báo)
    theme = 'admin', -- 'admin' | 'default' | 'police' | 'doctor' (theme của hc_announce)
    -- Những bậc độ hiếm (trong ox_inventory, hoặc trong Config.Rewards với xe/tiền) sẽ kích hoạt thông báo + ăn mừng + pháo hoa
    rarities = {
        epic = true,
        legendary = true,
        mythic = true,
    },
    messages = {
        legendary = {
            'CHÚC MỪNG %s VỪA NỔ HŨ HUYỀN THOẠI — TRÚNG %s TẠI VÒNG QUAY MAY MẮN!',
            'SIÊU PHẨM ĐÃ CÓ CHỦ! %s VỪA QUAY TRÚNG %s (HUYỀN THOẠI) CỰC HIẾM!',
            'CẢ THÀNH PHỐ XÔN XAO! %s VỪA RINH NGAY %s TỪ VÒNG QUAY MAY MẮN!',
        },
    },
    celebration = {
        enabled = true,
        animDict = 'amb@world_human_cheering@male_a',
        animName = 'base',
        duration = 4500, -- ms
    },
    fireworks = {
        enabled = true,
        bursts = 6,      -- Số phát pháo hoa bắn lên (legendary sẽ bắn x1.5)
        radius = 4.0,    -- Độ rộng tỏa quanh người quay / màn hình
        viewDistance = 65.0,
    },
}
Config.InventoryImages = 'https://cfx-nui-ox_inventory/web/images/'

Config.Rewards = {
    {
        id = 'lockpick_common',
        type = 'item',
        item = 'lockpick',
        amount = 1,
        category = 'TOOL',
        label = 'LOCKPICK',
        sublabel = 'x1',
        rarity = 'common',
        chance = 45,
        sellPrice = 500,
      
    },
    {
        id = 'lockpick_rare',
        type = 'item',
        item = 'lockpick',
        amount = 2,
        category = 'TOOL',
        label = 'LOCKPICK',
        sublabel = 'x2',
        rarity = 'rare',
        chance = 30,
        sellPrice = 1200,
    },
    {
        id = 'lockpick_epic',
        type = 'item',
        item = 'lockpick',
        amount = 3,
        category = 'TOOL',
        label = 'LOCKPICK',
        sublabel = 'x3',
        rarity = 'epic',
        chance = 18,
        sellPrice = 2500,
    },
    {
        id = 'lockpick_legendary',
        type = 'item',
        item = 'lockpick',
        amount = 5,
        category = 'SPECIAL TOOL',
        label = 'LOCKPICK',
        sublabel = 'x5 PACK',
        rarity = 'legendary',
        chance = 7,
        sellPrice = 5000,
    },

    --[[
    -- MẪU CONFIG XE (KHI NÀO BẠN MUỐN THÊM XE CHỈ CẦN MỞ COMMENT):
    {
        id = 'car_furia',
        type = 'vehicle',
        model = 'furia',
        category = 'SUPERCAR',
        label = 'FURIA',
        sublabel = '',
        rarity = 'legendary',
        chance = 5,
        sellPrice = 150000,
        image = 'https://cfx-nui-ox_inventory/web/images/furia.png', -- hoặc link ảnh xe
    },
    -- MẪU CONFIG TIỀN / CREDIT:
    {
        id = 'credit_1000',
        type = 'money',
        account = 'cash',
        amount = 1000,
        category = 'CREDIT',
        label = '1,000 $',
        sublabel = '',
        rarity = 'rare',
        chance = 20,
        sellPrice = 0,
    },
    ]]
}

Config.Locale = {
    promptSpin = '[%s] Quay thưởng',
    busy = 'Màn hình đang quay, vui lòng chờ giây lát!',
    notEnoughMoney = 'Bạn không đủ tiền để quay ($%s)!',
    notEnoughItem = 'Bạn cần %sx %s để quay!',
    popupTitle = 'Reward won',
    keepButton = 'Nhận',
    sellButton = 'Bán +$%s',
    receivedItem = 'Bạn đã nhận %sx %s!',
    receivedMoney = 'Bạn đã nhận $%s!',
    soldReward = 'Bạn đã bán phần thưởng lấy $%s!',
    inventoryFull = 'Túi đồ đã đầy, không thể nhận %s!',
    vehicleGranted = 'Bạn đã nhận xe %s!',
}
