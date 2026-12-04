import React from 'react';

// 同心声波：全片场记。产品图标就是「声波落进收纳桶」，所以每次发声都用这组弧。
export function SoundArcs({count = 4, size = 600, className = '', color = 'rgba(0,150,136,.55)'}) {
  return (
    <div className={'sound-arcs ' + className} style={{width: size, height: size}}>
      {Array.from({length: count}).map((_, i) => (
        <span key={i} className={'sound-arc arc-' + i} style={{borderColor: color, inset: 0}} />
      ))}
    </div>
  );
}

const BARS = [.28, .52, .86, .62, 1, .74, .4, .58, .92, .48, .7, .34, .82, .55, 1, .66, .38, .78, .5, .9, .42, .64, .3, .72];

export function Waveform({bars = BARS, className = '', color = '#fff', width = 4, gap = 6, height = 64}) {
  return (
    <div className={'waveform ' + className} style={{height, gap}}>
      {bars.map((v, i) => (
        <span key={i} className="wave-bar" style={{width, height: Math.max(4, v * height), background: color}} />
      ))}
    </div>
  );
}

// 收纳容器：图标里的桶、搬家纸箱、Obsidian 文件夹共用同一种圆角容器轮廓。
export function Container({label, sub, className = '', tone = 'teal'}) {
  return (
    <div className={'container-shape tone-' + tone + ' ' + className}>
      <div className="container-lid" />
      <div className="container-body">
        {sub && <span className="container-sub">{sub}</span>}
        {label && <span className="container-label">{label}</span>}
      </div>
    </div>
  );
}

export function Tag({children, tone = 'teal', className = ''}) {
  return <span className={'tag tone-' + tone + ' ' + className}>{children}</span>;
}
