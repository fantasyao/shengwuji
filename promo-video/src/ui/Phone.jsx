import React from 'react';
import {Icon} from './icons.jsx';

export function StatusBar({time = '10:24', dark = false}) {
  return (
    <div className={'status-bar' + (dark ? ' dark' : '')}>
      <span className="status-time">{time}</span>
      <span className="status-right">
        <span className="status-lte">LTE</span>
        <span className="status-signal"><i /><i /><i /><i /></span>
        <span className="status-battery"><i /></span>
      </span>
    </div>
  );
}

// 手机外壳：内部按逻辑 dp 尺寸排版，再整体放大。成片里界面正文 ≥22px 靠 scale 保证。
export function Phone({children, width = 300, height = 650, scale = 1.8, className = '', style = {}}) {
  return (
    <div className={'phone-shell ' + className} style={{width: width * scale, height: height * scale, ...style}}>
      <div className="phone-scale" style={{width, height, transform: `scale(${scale})`}}>
        <div className="phone-body">
          <div className="phone-screen">{children}</div>
        </div>
      </div>
    </div>
  );
}

export function BrowserPage() {
  return (
    <div className="browser-page">
      <StatusBar time="10:24" />
      <div className="browser-url">
        <Icon name="lock" size={12} />
        <span>read.example.com/notes</span>
      </div>
      <div className="browser-article">
        <div className="browser-kicker">长文 · 12 分钟</div>
        <div className="browser-title">把每天的想法，留在手边</div>
        <div className="browser-meta">2026-11-10 · 阅读笔记</div>
        <p>真正有用的记录，往往发生在你正忙着别的事情的时候。</p>
        <p>等车、走路、收拾房间，脑子里冒出一句话，等你打开笔记软件，它已经不见了。</p>
        <div className="browser-image" />
        <p>所以记录的工具应该更轻：不需要跳转，不需要找输入框，说完就能回到手头的事。</p>
        <p>下面这几个方法，适合把零散的想法先接住，再慢慢整理。</p>
      </div>
      <div className="screen-scrim" />
    </div>
  );
}
