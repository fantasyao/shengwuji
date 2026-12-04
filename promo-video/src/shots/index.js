// 每个 plan.json 镜头 → 一个视图 + 一条主时间线构建函数。
import {HookView, buildHook} from './hook.jsx';
import {BrandView, buildBrand} from './brand.jsx';
import {CapsuleView, buildCapsule} from './capsule.jsx';
import {ItemsView, buildItems} from './items.jsx';
import {OfflineView, buildOffline} from './offline.jsx';
import {ObsidianView, buildObsidian} from './obsidian.jsx';
import {RecapView, buildRecap} from './recap.jsx';
import {CloseView, buildClose} from './close.jsx';

export const SHOT_VIEWS = {
  hook: HookView,
  brand: BrandView,
  capsule: CapsuleView,
  items: ItemsView,
  offline: OfflineView,
  obsidian: ObsidianView,
  recap: RecapView,
  close: CloseView,
};

export const SHOT_BUILDERS = {
  hook: buildHook(),
  brand: buildBrand(),
  capsule: buildCapsule(),
  items: buildItems(),
  offline: buildOffline(),
  obsidian: buildObsidian(),
  recap: buildRecap(),
  close: buildClose(),
};
