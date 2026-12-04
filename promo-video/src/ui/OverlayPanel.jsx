import React from 'react';
import {Icon} from './icons.jsx';
import {Waveform} from './atoms.jsx';

// 双色胶囊：产品最核心的形状。上暖白 / 下绿、中缝、细白描边，尺寸 24×80dp。
export function CapsuleHandle({className = '', style = {}}) {
  return (
    <div className={'capsule-handle ' + className} style={style}>
      <div className="capsule-top">
        <Icon name="bolt" size={22} className="capsule-bolt" />
      </div>
      <div className="capsule-seam" />
      <div className="capsule-bottom">
        <span className="capsule-label">闪记</span>
      </div>
    </div>
  );
}

function CardActions() {
  return (
    <div className="ov-card-actions">
      <Icon name="delete" size={17} />
      <Icon name="alarm" size={17} />
      <Icon name="paste" size={17} />
      <Icon name="chat" size={17} />
      <Icon name="lock" size={17} />
    </div>
  );
}

export function OverlayExpandedCard({className = ''}) {
  return (
    <div className={'ov-card ov-card-expanded ' + className}>
      <div className="ov-card-time-row">
        <span className="ov-time">10:24</span>
        <span className="ov-tags">
          <Icon name="flag" size={13} />
          <Icon name="star" size={13} />
          <Icon name="bulb" size={13} />
          <Icon name="check" size={13} />
        </span>
        <Icon name="up" size={15} className="ov-collapse" />
      </div>
      <div className="ov-card-body">
        周六晚上八点提醒我去看电影
        <div className="ov-time-pill"><span>周六晚上八点</span></div>
      </div>
      <div className="ov-card-divider" />
      <CardActions />
    </div>
  );
}

export function OverlayCollapsedCard({text, className = '', tag}) {
  return (
    <div className={'ov-card ov-card-collapsed ' + className}>
      <span className="ov-checkbox" />
      {tag && <span className={'ov-tag-emoji ' + tag}>{tag}</span>}
      <span className="ov-collapsed-text">{text}</span>
    </div>
  );
}

export function OverlayPanel({className = ''}) {
  return (
    <div className={'ov-panel ' + className}>
      <div className="ov-header">
        <span className="ov-hbtn"><Icon name="add" size={20} /></span>
        <span className="ov-hbtn"><Icon name="paste" size={18} /></span>
        <span className="ov-hbtn"><Icon name="unfold" size={19} /></span>
        <span className="ov-hbtn"><Icon name="noteAdd" size={18} /></span>
        <span className="ov-hbtn"><Icon name="mic" size={19} /></span>
      </div>
      <div className="ov-list">
        <OverlayExpandedCard />
        <OverlayCollapsedCard text="洗发露在 3 号箱子" />
        <OverlayCollapsedCard text="给视频补一段环境声" tag="💡" />
        <OverlayCollapsedCard text="周五前把发票整理好" tag="⭐" />
        <OverlayCollapsedCard text="电风扇在桌上" />
      </div>
      <div className="ov-voice-row">
        <span className="ov-voice-dot" />
        <Waveform height={26} width={3} gap={4} color="#fff" />
        <span className="ov-voice-label">正在听…</span>
      </div>
    </div>
  );
}

export function CalendarToast({className = ''}) {
  return (
    <div className={'calendar-toast ' + className}>
      <span className="toast-check"><Icon name="check" size={16} /></span>
      <div className="toast-copy">
        <strong>已加入系统日历</strong>
        <span>周六 20:00 · 提醒我去看电影</span>
      </div>
    </div>
  );
}

export function VolumeKey({className = ''}) {
  return (
    <div className={'volume-key-wrap ' + className}>
      <div className="volume-key">
        <span className="vk-plus" />
        <span className="vk-minus" />
      </div>
      <div className="volume-key-label">长按音量键</div>
    </div>
  );
}
