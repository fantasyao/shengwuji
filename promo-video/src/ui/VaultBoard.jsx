import React from 'react';
import {Icon} from './icons.jsx';

export function NoteCard() {
  return (
    <div className="note-card">
      <div className="note-card-top">
        <span className="note-file-badge"><Icon name="file" size={20} />随手记</span>
        <span className="note-date">2026-11-10 21:40</span>
      </div>
      <div className="note-rule" />
      <pre className="note-md">
        <span className="md-line"><span className="md-dim">---</span></span>
        <span className="md-line"><span className="md-key">声物记</span>: 随手记</span>
        <span className="md-line"><span className="md-key">created</span>: 2026-11-10 21:40</span>
        <span className="md-line"><span className="md-key">audio</span>: 录音-2140.wav</span>
        <span className="md-line"><span className="md-dim">---</span></span>
        <span className="md-line">&nbsp;</span>
        <span className="md-line"><span className="md-body">今晚把视频的环境声补上。</span></span>
        <span className="md-line"><span className="md-body">时间轴第三段留两秒空白。</span></span>
        <span className="md-line">&nbsp;</span>
        <span className="md-line"><span className="md-link">![[录音-2140.wav]]</span></span>
        <span className="md-line"><span className="md-link">![截图](images/截图-2140.png)</span></span>
      </pre>
      <div className="note-attachments">
        <span className="attach-chip"><Icon name="play" size={16} />录音-2140.wav</span>
        <span className="attach-chip"><Icon name="image" size={16} />截图-2140.png</span>
      </div>
      <div className="note-caret" />
    </div>
  );
}

export function MdFileChip() {
  return (
    <div className="md-file-chip">
      <span className="md-chip-icon"><Icon name="file" size={30} /></span>
      <div className="md-chip-copy">
        <strong>2026-11-10_2140.md</strong>
        <span>Markdown · 2 个附件</span>
      </div>
    </div>
  );
}

export function VaultFolder() {
  return (
    <div className="vault-folder">
      <div className="folder-tab">声物记归档</div>
      <div className="folder-body">
        <div className="folder-file f1"><Icon name="file" size={18} />2026-11-10_2140.md</div>
        <div className="folder-file f2"><Icon name="file" size={18} />2026-11-09_0830.md</div>
        <div className="folder-file f3"><Icon name="file" size={18} />2026-11-08_2205.md</div>
        <div className="folder-folder"><Icon name="folder" size={22} />附件 / 录音 / 图片</div>
      </div>
      <div className="folder-front" />
    </div>
  );
}

export function NoteNode({className = '', label}) {
  return (
    <div className={'note-node ' + className}>
      <span className="node-dot" />
      {label && <span className="node-label">{label}</span>}
    </div>
  );
}

export function VaultGraph() {
  return (
    <div className="vault-graph">
      <NoteNode className="n1" label="随手记" />
      <NoteNode className="n2" label="物品" />
      <NoteNode className="n3" label="灵感" />
      <span className="graph-line l1" />
      <span className="graph-line l2" />
      <span className="graph-line l3" />
    </div>
  );
}
