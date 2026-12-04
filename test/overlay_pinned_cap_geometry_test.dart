import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:shengwuji_app/overlay/overlay_constants.dart';
import 'package:shengwuji_app/overlay/widgets/overlay_diary_card.dart';

/// 置顶红尖端几何回归（2026-11-10 用户第二次反馈「白边明显更细、红色仍占满
/// 整条右弧」后补的数值断言）：纯函数 [pinnedCapGeometry] 与画笔同源。
void main() {
  // 层高 = 收起态内容区高（胶囊总高减两侧描边）
  final layerHeight =
      OverlayConstants.cardHeight - 2 * OverlayConstants.cardBorderWidth;
  final g = pinnedCapGeometry(layerHeight);

  test('圆心 = 描边中线处的胶囊外弧圆心（勿写死 0.5）', () {
    // 层右缘贴在描边中线上，圆心相对层左缘的偏移 = 半描边宽；
    // 描边加厚后圆心若仍写死 0.5 会左偏，在转角处把白边啃细
    expect(
      g.centerX,
      closeTo(OverlayConstants.cardBorderWidth / 2, 1e-9),
      reason: '圆心必须随 cardBorderWidth 参数化，与红尖端层偏移同源',
    );
  });

  test('半径 = 描边内缘（不许吃到白描边，否则白边变细）', () {
    // 胶囊外弧半径 = cardHeight/2，描边内缘 = 外弧半径 - 描边宽
    expect(
      g.radius,
      closeTo(
        OverlayConstants.cardHeight / 2 - OverlayConstants.cardBorderWidth,
        1e-9,
      ),
      reason: '半径必须落在描边内缘；取「层高一半 + 0.5」= 描边中线会啃掉半边白线',
    );
    expect(g.radius, lessThanOrEqualTo(OverlayConstants.cardHeight / 2));
  });

  test('红区起点沿弧走 1/5（54°），不再贴弧的转弯起点', () {
    // θ = (0.5 - 1/5)×π = 54°；截断线 x = 圆心 + r·cosθ
    final cutAngle = (0.5 - 0.2) * math.pi;
    expect(g.clipX, closeTo(g.centerX + g.radius * math.cos(cutAngle), 1e-9));
    // 弓形极值点相对内容区顶/底的内缩量 = r·(1 - sinθ) ≈ 4.1dp
    //（r = 21.5 随 1.5dp 白边；1dp 白边时 r=22 → 4.2）
    final edgeInset = g.radius * (1 - math.sin(cutAngle));
    expect(edgeInset, closeTo(4.11, 0.02));
  });

  test('红区横向只剩右端月牙（≈0.41r），不再占满弧形', () {
    final cutAngle = (0.5 - 0.2) * math.pi;
    final redWidth = g.centerX + g.radius - g.clipX;
    expect(redWidth, closeTo(g.radius * (1 - math.cos(cutAngle)), 1e-9));
    // r = 21.5（1.5dp 白边）→ 8.86；1dp 白边时 r=22 → 9.07
    expect(redWidth, closeTo(8.86, 0.02));
    expect(redWidth, lessThan(g.radius / 2), reason: '红区宽度须明显小于半弧半径');
  });
}
