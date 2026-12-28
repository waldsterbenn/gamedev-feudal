# Game Design Document (GDD) — Management Module

---

## 1. Module Overview & Core Loop

The management module handles the transformation of a raw, unsettled wilderness into a structured, economically viable feudal estate. The player acts as a lowborn nobleman sent to the frontier by royal decree to build a foothold for the King.

NPC workers are physical agents visible in the 3D world—referred to as **Populants** within the management context—who live, consume, commute, and labor based on macro-economic data tables calculated by this module.

### The Core Management Loop (Phase One)

```

[Survey Wilderness Node] ➔ [Deploy Work Camp] ➔ [Construct Extraction Buildings] ➔ [Gather Raw Resources] ➔ [Upgrade Settlement Status]

```

---

## 2. Territory & World Map (Node-Based System)

Instead of an arbitrary tile grid, the world map is represented as an organic network of discrete **Territory Nodes**. Each node acts as a distinct point of geographical interest, a clearing, or an economic hub, serving as the absolute lowest unit of land that can be controlled, leased, or contracted.

### 2.1 Node Properties & Fertilities
Every node contains all agricultural and environmental fertility attributes. Regional biomes alter the decimal strength of these attributes rather than binary spawning them.

*   **Fertility Range:** All values are represented as a float from `0.0` (completely barren) to `1.0` (ideal paradise).
*   **Dynamic Forestry System:** Wood management is a live ecological system rather than a static resource node. It is split into two metrics:
    *   **Timber Fertility:** The static capacity of the soil to grow trees (`0.0` to `1.0`). Dictates the natural regeneration speed of the forest canopy.
    *   **Canopy Density:** The current physical volume of standing wood on the node (`0.0` to `1.0`). Clear-cutting depletes this value.

### Agricultural Suppression & Ecosystem Interaction
High tree coverage chokes out fields. Conversely, clear-cutting a forest strips away the shade required by sensitive wild resources. 

**Effective crop yield is calculated as:**
$$Fertility_{effective} = Fertility_{base} \times (1.0 - CanopyDensity)$$

> ⚠️ **Ecosystem Note:** Wild foraging yields (like mushrooms) scale down linearly as canopy protection is removed.

---

## 3. Settlement Tiers & Evolution

Every settled node exists in an administrative state toggled manually by the player during Phase One.

### 3.1 Phase One Settlement Tiers

*   **Wilderness:** Unclaimed territory. Yields no taxes, cannot support buildings, carries high exploration risks, and remains completely dormant in the background data registry.
*   **Work Camp:** The mandatory first step of colonization. A transient, survival-focused outpost for extracting raw resources consisting of primitive structures (tents, dugout huts, charcoal woodstacks). Functions as live-in workplaces for laborers operating far from towns. *Starts completely bare with no starter resources or free jobs.*
*   **Village:** A permanent, stable civilian community centered around agricultural production and basic processing. Unlocks advanced blueprints.
*   **Town:** A major administrative and commercial hub focused on free artisans, trade, market commerce, and high-tier manufacturing.

### 3.2 Future Feature Blueprint: The Great Branch (Farm vs. Village)
*Note: This is a planned Phase Two feature. Phase One must lay the structural hooks to support this split.*

Upon upgrading a Work Camp, the player faces a permanent socio-economic choice regarding how the node's property and social hierarchy evolve:


```

```
            ┌──> [Farm] ───────> [Manor / Fortified Seat] (Feudal Path)

```

[Wilderness] ───>┤
└──> [Village] ───> [Town] (Communal / Burgher Path)

```

#### Path A: The Village & Town Path (Communal / Commercial)
*   **Property Model:** Divided into individual Burgage Plots rented by free citizens.
*   **Social Track:** Inhabitants evolve down the Burgher path. Free artisans and merchants move here independently to purchase plots and operate private workshops.
*   **Rights:** These nodes are uniquely eligible to receive legal charters, grant market rights, and form self-governing town councils.

#### Path B: The Farm & Manor Path (Private / Feudal Enterprise)
*   **Property Model:** The entire node is operated as a single, top-down agricultural enterprise. There are no private plots.
*   **Social Track:** Inhabited by a single head manager (tenant farmer) and the direct employees/laborers who live on-site. Artisans can reside here, but only as direct servants of the farm master.
*   **Evolution:** Can grow into massive agricultural complexes (barns, stables, worker quarters). If managed directly by a nobleman (like the player character), it can be elevated to a Manor House, unlocking defensive fortifications (palisades, moats, stone keeps) subject to royal permission.
*   **Starting Condition:** The player is intended to establish a private Farm for themselves during the initial phase of the early game.

---

## 4. Phase One Building System (Open List Architecture)

To maximize performance and accelerate development prototyping, Phase One drops all building slot limits and structural position requirements. Once a node is controlled, the player can construct any available building blueprint instantly, provided they have the required resources in their inventory.

### Primitive Camp Structures
*   **Leather Tents / Dugouts:** Extremely low-cost housing using only raw hides or unrefined timber. Low comfort metrics.
*   **Charcoal Woodstacks:** Functional camp workspace that slowly converts raw timber into charcoal for winter fuel and basic smelting.
*   **Covered Work Area:** Basic covered work zones allowing carpenters and masonry workers to bypass negative weather modifiers without requiring heavy stone infrastructure.

---

## 5. Workforce & Labor Allocation System

The workforce system decouples individual physical characters from specific daily tasks. Instead, it relies on a **Supply and Demand Matching Model** handled entirely at the node level.

### 5.1 Characters, Residing, and Commuting
1.  **The Population Pipeline:** Populants do not materialize automatically out of thin air. The player must find NPCs wandering the open world, actively recruit them to their faction, and then manually assign them to reside at a controlled node.
2.  **Residential Lock:** When a Populant is assigned to a node, that node becomes their primary residence. They consume food from its inventory and use its local housing (tents/hovels).
3.  **The Commuting Rule:** A Populant assigned to Node A can fulfill a job slot on Node A **OR** any directly connected neighboring node on the world map graph. This allows a central Village node to act as a residential hub while its workers commute out to a neighboring mining or logging Camp.

### 5.2 How Job Openings are Created
Job slots are generated via three distinct sources:

*   **Node-Based Default Jobs:** As long as a node has at least Camp status, the player can manually open environmental jobs via the UI (e.g., foraging, woodcutting, or gathering surface stone).
*   **Construction Orders:** Ordering a building automatically generates temporary Builder/Carpenter job slots on that node until construction is complete.
*   **Building-Driven Jobs:** Completing a specialized structure automatically registers its permanent job slots to the node (e.g., a finished Smithy creates a "Smith" job slot).

---

## 6. Phase One Jobs & Resource Ecosystem

### 6.1 Job Roles

| Job | Primary Yield | Environmental Modifier |
| :--- | :--- | :--- |
| **Forager** | Berries, Mushrooms | Mushroom production drops heavily if the surrounding `canopy_density` falls, reflecting a loss of shaded, damp soil. |
| **Iron Miner** | Iron Ore | Hosted by the same Forager Hut posts as the Forager; yield scales with the node's `Iron Ore` fertility. |
| **Woodcutter** | Timber | Directly degrades the node's `canopy_density` with every unit gathered, leading to structural deforestation and diminishing yield returns over time. |
| **Make Tool** | Tools (consumes Iron Ore) | Smithy job (2 posts): slow craft — 8 worker-days + 2 Iron Ore → 1 Tool. Tools are stored and capped at 40. |

### 6.2 Localized Inventory & Logistics
Phase One utilizes a **Localized Inventory Model**. Each territory node tracks and holds its own physical commodities. Production happens locally, and consumption pulls locally.

*   **The Pull Rule:** When constructing a building on a node, the system checks the local stockpile first. If resources are missing, it can automatically pull them from any directly connected neighboring node at a slight speed penalty.
*   **The Push Rule:** Workers harvesting in a node always deposit raw resources into the stockpile where the workplace sits.

```

---

## 7. Implemented Slice Systems (2026-11-01, through PR #93)

> This section records the systems **as shipped** in the playable slice — the authoritative mechanics, not aspirations. Narrative design background: `docs/wayfinder/findings/12-famine-ration-debt-and-settlement.md`; ticket chain #85→#93.

### 7.1 Building-Driven Capacity & Stockpile Caps (#85, PR #87)

*   **Job caps come from buildings.** A zone's assignable count per category is capped by its completed buildings (`max_jobs` per blueprint): Lumber Camp → woodcutters, Forager Hut → foragers, Foreman's Tent → 1 foreman. Tent → housing for 4 residents each.
*   **Tent auto-fill:** establishing a camp auto-queues the first Tent; each **completed** tent spawns new peasants up to housing capacity (first tent 2→4, +4 each) via the real `building_completed` signal.
*   **Stockpile caps stack per resource** from completed buildings (Lumber Camp 100 Timber, Forager Hut 50 Berries / 50 Mushrooms / 60 Iron Ore, Smithy 40 Tools). Production clamps at the per-resource cap.
*   **Storage audit (fixed in PR #93):** effective capacity = `max(200, stacked caps + 40 headroom)`. Overflow is discarded **round-robin across resources** and surfaced via a `storage_discarded` signal → ManagementAPI toast (`📦 Storage full …`). The 40-item headroom absorbs famine-scavenge overflow, which deliberately bypasses per-resource caps (see 7.2). Historical bug: the audit used a fixed total of 200 and silently discarded stock whenever stacked caps exceeded it (the "phantom Timber drain" — 59 silent discards in a live session).

### 7.2 Famine: Sticky Latch + Ration-Debt Ledger (#88 → PR #92 → PR #93)

Famine is not a status you escape — it is a **debt you grind out of**.

*   **Latch:** the day residents go unfed, the zone latches into famine (sticky). Workplaces go unmanned; every resident moves to the **"🌾 Living off the land"** category (shown like any worker row; the other category rows hide while latched).
*   **Ration debt:** `2` rations/resident/day accrue while latched (`FAMINE_DEBT_RATE`). The ledger position is `food − famine_deficit`.
*   **Living off the land:** latched residents gather a trickle at 30% of forager yield per resting resident (`TRICKLE_RATE 0.30`). While debt is outstanding, a scavenge floor guarantees `resting × 2 + max(1, residents / 4)` food/day — this floor deliberately ignores per-resource caps so recovery cannot deadlock on a full pantry.
*   **Exit condition:** debt ≤ 0 **and** `food ≥ residents × 3` (`FAMINE_EXIT_BUFFER`). After exit the pantry re-banks at the organic trickle; a camp producing zero food will eat its pantry and **re-latch — by design**.
*   **Work through starvation (`T` / inspection button):** the player may keep building while latched — construction runs at half speed and the debt **deepens** (floor gross < accrual at working counts). Progress vs. survival gamble.
*   **Assignment lockout:** while latched, `ManagementAPI.adjust_job_target` refuses all assignments (returns `false` + explanatory toast). The +1 buttons render disabled and the G/F/M keys are refused. `order_building` is a separate path — **buildings can be queued and built during famine**.
*   **Measured grind:** 8-resident camp with zero food production ≈ 20 famine days; 2-resident ≈ 6. Post-exit recovery adds ~3 bank days to the 3× buffer.
*   **UI:** dark FaminePanel with bold status, explanation, work-through toggle + description, and the 🌾 row; starvation count and trend indicators stay visible.

*   **Camp-start leeway:** establishing a camp grants **founding provisions** — `CAMP_FOUNDING_RATIONS = 40` rations, split 20 Berries / 20 Mushrooms (`ZoneNode.grant_founding_provisions`). A fresh 2-resident camp therefore opens at 60 rations instead of 20, giving ~16 days before famine even after the auto-queued Tent doubles the population to 4 — enough time to finish the Tent, gather the shortfall, and build a Forager Hut. Applies to every zone, so zones without an authored `initial_stockpile` no longer start at 0 food.
*   **Food countdown bar:** the ZoneInspectionMenu shows a **Food reserves** progressbar under Organization **only when starvation is pending** — i.e. the pantry is dwindling (net food change < 0) or the zone is already in famine. Hidden in wilderness and when production keeps the pantry stable/growing. It reads `ZoneNode.get_food_days_remaining()`: days until the pantry empties at the current **net** food burn rate (`stock_trends` Berries + Mushrooms; falls back to `-residents` before the first tick). ≤ 3 days tints the label red; during famine it reads 0 and "FAMINE". Bar fills to 15 days (`FOOD_BAR_MAX_DAYS`); beyond that it stays full while the label reports the exact count.

### 7.3 Camp Organization Gauge (gauge shipped in PR #93; #86 open for the deeper system)

*   **Gauge 0–100**, displayed as a progressbar labeled "Organization" directly under Canopy Density in the ZoneInspectionMenu.
*   **Flows:** foreman assigned → **+10/day**; no foreman → **−5/day** idle decay; famine → **−20/day** drain.
*   **Bonus:** resource yield bonus = `min(org, 25)/100` — up to **+25%**, hard-capped.

### 7.4 Controls (slice, config-driven `data/ui/keybindings.tres`)

| Key | Action |
| :-- | :-- |
| `Tab` | Management mode |
| `1–9` | Select zone |
| `B` | Order building (cycles selection) |
| `C` | Cycle building blueprint |
| `G` / `Shift+G` | Woodcutter target +1 / −1 |
| `F` / `Shift+F` | Forager target +1 / −1 |
| `M` / `Shift+M` | Foreman target +1 / −1 |
| `I` / `Shift+I` | Iron Miner target +1 / −1 (Forager Hut) |
| `J` / `Shift+J` | Make Tool target +1 / −1 (Smithy) |
| `T` | Toggle work-through starvation (selected zone) |
| `Esc` | Close inspection |

All management keys are **refused during famine** except `B`/`C` (building orders) and `T` (the escape valve).

### 7.5 Iron Ore → Tools Production Chain

*   **Iron Ore** is a raw resource extracted by the new **Iron Miner** job. The Forager Hut blueprint enables both jobs (`job_type = "forager"`, `extra_job_types = ["iron_miner"]`); its `max_jobs = 2` posts are shared between Forager and Iron Miner. Yield = `iron_miners × 3 × Iron Ore fertility × foreman_mult`, clamped at Forager Hut's 60 Iron Ore storage cap.
*   **Smithy** (`smithy.tres` / `scenes/world/buildings/smithy.tscn`): build cost 60 Timber, 120 work, `max_jobs = 2`, `job_type = "make_tool"`, adds 40 Tools storage cap.
*   **Make Tool:** deliberately slow input-consuming craft. Each assigned smith adds `1.0` to the zone's `craft_progress` per day (+ foreman Organization bonus); every `8.0` worker-days consume **2 Iron Ore** and produce **1 Tool** (1 smith ≈ 8 days/tool, 2 smiths ≈ 4 days/tool). Progress parks at the ready threshold when ore or Tool storage is exhausted and resets when unmanned.
*   **Fertilities:** each zone has an `Iron Ore` fertility (WorldInitializer: forest 0.35, meadow 0.20, fen 0.15, mixed 0.20–0.30).
*   **UI:** stock grid shows Iron Ore and Tools with trend arrows; inspection rows/buttons for Iron Miner and Make Tool appear once their building is completed. Keys `I` / `J` mirror `F` / `G` / `M`.