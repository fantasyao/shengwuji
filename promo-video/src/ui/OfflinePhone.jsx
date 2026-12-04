import React from 'react';
import {Icon} from './icons.jsx';
import {Waveform} from './atoms.jsx';
import {StatusBar} from './Phone.jsx';

export function OfflinePhone() {
  return (
    <div className="offline-device-wrap">
      <div className="offline-ring ring-1" />
      <div className="offline-ring ring-2" />
      <div className="offline-device">
        <div className="device-screen">
          <StatusBar time="09:41" dark />
          <div className="rec-head">
            <span className="rec-dot" />
            <span>语音速记 · 00:12</span>
          </div>
          <div className="rec-wave"><Waveform height={92} width={6} gap={8} color="rgba(255,255,255,.92)" /></div>
          <div className="rec-result">
            <div className="rec-result-label">识别结果</div>
            <div className="rec-result-text">洗发露在 3 号箱子</div>
          </div>
          <div className="rec-hint">说完停一下，自动保存</div>
        </div>
        <div className="device-cutaway">
          <div className="board-line" />
          <div className="sense-chip">
            <span className="chip-glow" />
            <span className="chip-name">SenseVoice</span>
            <span className="chip-sub">离线模型 · 本机运行</span>
          </div>
          <div className="board-dot d1" />
          <div className="board-dot d2" />
          <div className="board-dot d3" />
        </div>
      </div>
      <div className="local-badge"><Icon name="lock" size={20} />本机处理</div>
    </div>
  );
}

export function CloudOff({className = ''}) {
  return (
    <div className={'cloud-off ' + className}>
      <span className="cloud-icon"><Icon name="cloudOff" size={54} /></span>
      <span className="cloud-strike" />
      <span className="cloud-label">不经过云端</span>
    </div>
  );
}

export function AirplaneTile() {
  return (
    <div className="airplane-tile">
      <span className="airplane-icon"><Icon name="wifiOff" size={26} /></span>
      <div className="airplane-copy">
        <strong>飞行模式</strong>
        <span>断网也能识别</span>
      </div>
      <div className="neu-switch on light"><span /></div>
    </div>
  );
}

export function DataRing() {
  return (
    <div className="data-ring">
      <div className="ring-arc" />
      <span className="ring-label">数据留在本机</span>
    </div>
  );
}
