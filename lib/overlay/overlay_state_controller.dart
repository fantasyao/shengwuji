import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'overlay_constants.dart';

enum OverlayPanelState { collapsed, expanded, edgeLine }

class OverlayStateController extends ChangeNotifier {
  OverlayPanelState _state = OverlayPanelState.collapsed;

  OverlayPanelState get state => _state;

  bool get isCollapsed => _state != OverlayPanelState.expanded;

  bool get isEdgeLine => _state == OverlayPanelState.edgeLine;

  bool get isExpanded => _state == OverlayPanelState.expanded;

  void toggle() {
    if (isCollapsed) {
      expand();
    } else {
      collapse();
    }
  }

  void expand() {
    if (_state == OverlayPanelState.expanded) return;
    _state = OverlayPanelState.expanded;
    notifyListeners();
  }

  void collapse() {
    if (_state == OverlayPanelState.collapsed) return;
    _state = OverlayPanelState.collapsed;
    notifyListeners();
  }

  void enterEdgeLine() {
    if (_state == OverlayPanelState.edgeLine) return;
    _state = OverlayPanelState.edgeLine;
    notifyListeners();
  }

  void exitEdgeLine() {
    if (_state != OverlayPanelState.edgeLine) return;
    _state = OverlayPanelState.collapsed;
    notifyListeners();
  }

  Size get panelSize {
    return switch (_state) {
      OverlayPanelState.collapsed => Size(
        OverlayConstants.handleWidth.toDouble(),
        OverlayConstants.handleHeight.toDouble(),
      ),
      OverlayPanelState.edgeLine => Size(
        OverlayConstants.edgeLineWindowWidth,
        OverlayConstants.edgeLineHeight,
      ),
      OverlayPanelState.expanded => const Size(-1, -1),
    };
  }
}
