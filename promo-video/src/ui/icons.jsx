import React from 'react';
// Material Icons：与声物记 Flutter 界面使用同一套图标字体，码位取自 Flutter SDK
// packages/flutter/lib/src/material/icons.dart。这样重建的界面不是近似几何图形，
// 图标形状、粗细与真机一致。
export const ICONS = {
  mic: '\ue3e1',
  micNone: '\ue3e1',
  search: '\ue567',
  filter: '\uf068',
  download: '\ue201',
  settings: '\ue57f',
  bookmark: '\ue0f1',
  add: '\ue047',
  paste: '\ue192',
  unfold: '\ue68e',
  noteAdd: '\uf22e',
  alarm: '\ue072',
  lock: '\ue3b1',
  chat: '\ue155',
  check: '\ue156',
  checkCircle: '\ue159',
  delete: '\ue1bb',
  play: '\uf00a0',
  pause: '\uf0056',
  star: '\uf01d4',
  bulb: '\ue37c',
  editNote: '\uf05f0',
  flag: '\ue28e',
  calendar: '\uf06bb',
  wifiOff: '\ue6eb',
  cloudOff: '\ue173',
  folder: '\ue2a3',
  file: '\ue1bf',
  inventory: '\uf822',
  place: '\uf009e',
  bolt: '\ue0ee',
  tune: '\ue683',
  archive: '\ue091',
  sync: '\uf0207',
  close: '\ue16a',
  up: '\ue356',
  more: '\ue402',
  down: '\ue246',
  attach: '\ue0b1',
  image: '\ue332',
  wave: '\ue2e3',
};

export function Icon({name, size = 24, color, className = '', style = {}}) {
  return (
    <i className={'mi ' + className} style={{fontSize: size, color, ...style}}>
      {ICONS[name] || ''}
    </i>
  );
}
