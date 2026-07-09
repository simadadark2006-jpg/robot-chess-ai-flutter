import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  bool firebaseEnabled = true;
  String firebaseStatus = 'Firebase đã kết nối.';

  try {
    await Firebase.initializeApp(
      options: DefaultFirebaseOptions.currentPlatform,
    );
  } catch (e) {
    firebaseEnabled = false;
    firebaseStatus = 'Firebase chưa kết nối: $e';
  }

  runApp(
    RobotChessApp(
      firebaseEnabled: firebaseEnabled,
      firebaseStatus: firebaseStatus,
    ),
  );
}

class RobotChessApp extends StatelessWidget {
  final bool firebaseEnabled;
  final String firebaseStatus;

  const RobotChessApp({
    super.key,
    required this.firebaseEnabled,
    required this.firebaseStatus,
  });

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Robot Chess AI',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        fontFamily: 'Segoe UI',
        scaffoldBackgroundColor: const Color(0xFF05070C),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF00F5FF),
          brightness: Brightness.dark,
        ),
      ),
      home: RobotChessHomePage(
        firebaseEnabled: firebaseEnabled,
        firebaseStatus: firebaseStatus,
      ),
    );
  }
}

class RobotChessHomePage extends StatefulWidget {
  final bool firebaseEnabled;
  final String firebaseStatus;

  const RobotChessHomePage({
    super.key,
    required this.firebaseEnabled,
    required this.firebaseStatus,
  });

  @override
  State<RobotChessHomePage> createState() => _RobotChessHomePageState();
}

class _RobotChessHomePageState extends State<RobotChessHomePage> {
  final math.Random _random = math.Random();
  final String gameSessionId = DateTime.now().millisecondsSinceEpoch.toString();

  int moveNumber = 0;

  late List<List<String>> board;
  int? selectedRow;
  int? selectedCol;
  Move? lastMove;

  bool busy = false;
  bool autoAi = true;
  bool gameOver = false;
  String winnerText = '';
  String status = 'Sẵn sàng. Người chơi đi quân trắng.';
  String aiHint = 'Chưa có gợi ý.';
  final List<String> logs = [];

  // Robot target in board coordinate. Row 0 is far side, row 7 is near player.
  double armRow = 6.8;
  double armCol = 3.5;
  double armLift = 1.0; // 0 = low, 1 = high
  double gripper = 0.0; // 0 = open, 1 = closed
  String? carriedPiece;
  int? hiddenRow;
  int? hiddenCol;

  double j1 = 90;
  double j2 = 72;
  double j3 = 88;
  double j4 = 75;
  double j5 = 92;
  double j6 = 20;

  // Góc nhìn bàn cờ 3D. Kéo chuột trên bàn để xoay.
  double boardYaw = 0.0; // trái/phải: -0.85 .. 0.85
  double boardPitch = 0.72; // độ nghiêng phối cảnh: 0.45 .. 1.05
  double boardZoom = 1.0;

  @override
  void initState() {
    super.initState();
    resetGame();
  }

  void resetGame() {
    board = [
      ['♜', '♞', '♝', '♛', '♚', '♝', '♞', '♜'],
      ['♟', '♟', '♟', '♟', '♟', '♟', '♟', '♟'],
      ['', '', '', '', '', '', '', ''],
      ['', '', '', '', '', '', '', ''],
      ['', '', '', '', '', '', '', ''],
      ['', '', '', '', '', '', '', ''],
      ['♙', '♙', '♙', '♙', '♙', '♙', '♙', '♙'],
      ['♖', '♘', '♗', '♕', '♔', '♗', '♘', '♖'],
    ];

    selectedRow = null;
    selectedCol = null;
    lastMove = null;
    busy = false;
    autoAi = true;
    gameOver = false;
    winnerText = '';
    moveNumber = 0;
    status = 'Sẵn sàng. Người chơi đi quân trắng.';
    aiHint = 'Chưa có gợi ý.';
    carriedPiece = null;
    hiddenRow = null;
    hiddenCol = null;
    armRow = 6.8;
    armCol = 3.5;
    armLift = 1.0;
    gripper = 0.0;
    boardYaw = 0.0;
    boardPitch = 0.72;
    boardZoom = 1.0;
    logs.clear();
    addLog('Khởi động Robot Chess AI.');
    addLog('Digital Twin 3D giả lập 6 trục đã sẵn sàng.');
    _updateJointValues();
    setState(() {});
    unawaited(_uploadGameState(event: 'reset_game'));
  }

  void addLog(String text) {
    final now = DateTime.now();
    final h = now.hour.toString().padLeft(2, '0');
    final m = now.minute.toString().padLeft(2, '0');
    final s = now.second.toString().padLeft(2, '0');
    logs.insert(0, '[$h:$m:$s] $text');
    if (logs.length > 12) logs.removeLast();
    unawaited(_uploadLog(text));
  }


  List<String> boardAsRows() {
    return board.map((row) => row.map((p) => p.isEmpty ? '.' : p).join(' ')).toList();
  }

  Map<String, dynamic> robotStateAsMap() {
    return {
      'armRow': armRow,
      'armCol': armCol,
      'armLift': armLift,
      'gripper': gripper,
      'j1_base': j1,
      'j2_shoulder': j2,
      'j3_elbow': j3,
      'j4_wrist1': j4,
      'j5_wrist2': j5,
      'j6_gripper': j6,
      'busy': busy,
      'carriedPiece': carriedPiece,
    };
  }

  Future<void> _uploadGameState({required String event}) async {
    if (!widget.firebaseEnabled) return;

    try {
      await FirebaseFirestore.instance
          .collection('robot_chess_sessions')
          .doc(gameSessionId)
          .set({
        'event': event,
        'updatedAt': FieldValue.serverTimestamp(),
        'status': status,
        'winnerText': winnerText,
        'gameOver': gameOver,
        'autoAi': autoAi,
        'moveNumber': moveNumber,
        'lastMove': lastMove == null
            ? null
            : {
                'from': squareName(lastMove!.fromRow, lastMove!.fromCol),
                'to': squareName(lastMove!.toRow, lastMove!.toCol),
              },
        'boardRows': boardAsRows(),
        'robotState': robotStateAsMap(),
      }, SetOptions(merge: true));
    } catch (e) {
      debugPrint('Firebase upload game state error: $e');
    }
  }

  Future<void> _uploadMove({
    required Move move,
    required String actor,
    required String piece,
    required String captured,
  }) async {
    if (!widget.firebaseEnabled) return;

    try {
      await FirebaseFirestore.instance
          .collection('robot_chess_sessions')
          .doc(gameSessionId)
          .collection('moves')
          .add({
        'createdAt': FieldValue.serverTimestamp(),
        'moveNumber': moveNumber,
        'actor': actor,
        'piece': piece,
        'captured': captured,
        'from': squareName(move.fromRow, move.fromCol),
        'to': squareName(move.toRow, move.toCol),
        'fromRow': move.fromRow,
        'fromCol': move.fromCol,
        'toRow': move.toRow,
        'toCol': move.toCol,
        'status': status,
        'gameOver': gameOver,
        'winnerText': winnerText,
        'robotState': robotStateAsMap(),
      });
    } catch (e) {
      debugPrint('Firebase upload move error: $e');
    }
  }

  Future<void> _uploadLog(String text) async {
    if (!widget.firebaseEnabled) return;

    try {
      await FirebaseFirestore.instance
          .collection('robot_chess_sessions')
          .doc(gameSessionId)
          .collection('logs')
          .add({
        'createdAt': FieldValue.serverTimestamp(),
        'text': text,
        'status': status,
        'moveNumber': moveNumber,
      });
    } catch (e) {
      debugPrint('Firebase upload log error: $e');
    }
  }

  bool isWhitePiece(String p) => ['♙', '♖', '♘', '♗', '♕', '♔'].contains(p);
  bool isBlackPiece(String p) => ['♟', '♜', '♞', '♝', '♛', '♚'].contains(p);

  String squareName(int r, int c) {
    const files = ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h'];
    return '${files[c]}${8 - r}';
  }

  Future<void> onArenaTap(Offset localPosition, Size size) async {
    if (busy) return;
    final square = BoardProjector.hitSquare(
      size,
      localPosition,
      yaw: boardYaw,
      pitch: boardPitch,
      zoom: boardZoom,
    );
    if (square == null) return;
    await onSquareTap(square.row, square.col);
  }

  Future<void> onSquareTap(int r, int c) async {
    if (gameOver) {
      setState(() => status = 'Ván cờ đã kết thúc. Bấm Reset để chơi lại.');
      return;
    }

    final piece = board[r][c];

    if (selectedRow == null || selectedCol == null) {
      if (piece.isNotEmpty && isWhitePiece(piece)) {
        setState(() {
          selectedRow = r;
          selectedCol = c;
          status = 'Đã chọn $piece tại ${squareName(r, c)}.';
        });
      }
      return;
    }

    final sr = selectedRow!;
    final sc = selectedCol!;

    if (sr == r && sc == c) {
      setState(() {
        selectedRow = null;
        selectedCol = null;
        status = 'Đã bỏ chọn quân.';
      });
      return;
    }

    if (piece.isNotEmpty && isWhitePiece(piece)) {
      setState(() {
        selectedRow = r;
        selectedCol = c;
        status = 'Đã chọn lại $piece tại ${squareName(r, c)}.';
      });
      return;
    }

    final move = Move(sr, sc, r, c);
    if (!isLegalMove(move, whiteTurn: true)) {
      setState(() => status = 'Nước đi không hợp lệ.');
      return;
    }

    await playMove(move, actor: 'Người chơi');
    if (autoAi && !busy && !gameOver) {
      await Future.delayed(const Duration(milliseconds: 500));
      await aiMove();
    }
  }

  bool isInside(int r, int c) => r >= 0 && r < 8 && c >= 0 && c < 8;

  bool isLegalMove(Move move, {required bool whiteTurn}) {
    if (!isInside(move.fromRow, move.fromCol) || !isInside(move.toRow, move.toCol)) {
      return false;
    }

    final piece = board[move.fromRow][move.fromCol];
    final target = board[move.toRow][move.toCol];
    if (piece.isEmpty) return false;
    if (whiteTurn && !isWhitePiece(piece)) return false;
    if (!whiteTurn && !isBlackPiece(piece)) return false;
    if (target.isNotEmpty) {
      if (whiteTurn && isWhitePiece(target)) return false;
      if (!whiteTurn && isBlackPiece(target)) return false;
    }

    final dr = move.toRow - move.fromRow;
    final dc = move.toCol - move.fromCol;

    switch (piece) {
      case '♙':
        return isPawnMove(move, white: true);
      case '♟':
        return isPawnMove(move, white: false);
      case '♖':
      case '♜':
        return (dr == 0 || dc == 0) && isPathClear(move);
      case '♗':
      case '♝':
        return dr.abs() == dc.abs() && isPathClear(move);
      case '♕':
      case '♛':
        return ((dr == 0 || dc == 0) || dr.abs() == dc.abs()) && isPathClear(move);
      case '♘':
      case '♞':
        return (dr.abs() == 2 && dc.abs() == 1) || (dr.abs() == 1 && dc.abs() == 2);
      case '♔':
      case '♚':
        return dr.abs() <= 1 && dc.abs() <= 1;
      default:
        return false;
    }
  }

  bool isPawnMove(Move move, {required bool white}) {
    final dir = white ? -1 : 1;
    final startRow = white ? 6 : 1;
    final dr = move.toRow - move.fromRow;
    final dc = move.toCol - move.fromCol;
    final target = board[move.toRow][move.toCol];

    if (dc == 0 && dr == dir && target.isEmpty) return true;
    if (dc == 0 &&
        dr == dir * 2 &&
        move.fromRow == startRow &&
        target.isEmpty &&
        board[move.fromRow + dir][move.fromCol].isEmpty) {
      return true;
    }
    if (dc.abs() == 1 && dr == dir && target.isNotEmpty) {
      return white ? isBlackPiece(target) : isWhitePiece(target);
    }
    return false;
  }

  bool isPathClear(Move move) {
    final dr = move.toRow - move.fromRow;
    final dc = move.toCol - move.fromCol;
    final stepR = dr == 0 ? 0 : dr ~/ dr.abs();
    final stepC = dc == 0 ? 0 : dc ~/ dc.abs();
    int r = move.fromRow + stepR;
    int c = move.fromCol + stepC;
    while (r != move.toRow || c != move.toCol) {
      if (board[r][c].isNotEmpty) return false;
      r += stepR;
      c += stepC;
    }
    return true;
  }

  List<Move> allLegalMoves({required bool whiteTurn}) {
    final moves = <Move>[];
    for (int r = 0; r < 8; r++) {
      for (int c = 0; c < 8; c++) {
        final p = board[r][c];
        if (p.isEmpty) continue;
        if (whiteTurn && !isWhitePiece(p)) continue;
        if (!whiteTurn && !isBlackPiece(p)) continue;
        for (int tr = 0; tr < 8; tr++) {
          for (int tc = 0; tc < 8; tc++) {
            final m = Move(r, c, tr, tc);
            if (isLegalMove(m, whiteTurn: whiteTurn)) moves.add(m);
          }
        }
      }
    }
    return moves;
  }

  int pieceValue(String p) {
    switch (p) {
      case '♙':
      case '♟':
        return 10;
      case '♘':
      case '♞':
      case '♗':
      case '♝':
        return 30;
      case '♖':
      case '♜':
        return 50;
      case '♕':
      case '♛':
        return 90;
      case '♔':
      case '♚':
        return 900;
      default:
        return 0;
    }
  }

  Move? chooseAiMove({required bool blackAi}) {
    final moves = allLegalMoves(whiteTurn: !blackAi);
    if (moves.isEmpty) return null;
    moves.sort((a, b) {
      final captureA = pieceValue(board[a.toRow][a.toCol]);
      final captureB = pieceValue(board[b.toRow][b.toCol]);
      final centerA = centerScore(a.toRow, a.toCol);
      final centerB = centerScore(b.toRow, b.toCol);
      return (captureB * 10 + centerB + _random.nextInt(4))
          .compareTo(captureA * 10 + centerA + _random.nextInt(4));
    });
    return moves.first;
  }

  int centerScore(int r, int c) {
    final dist = (3.5 - r).abs() + (3.5 - c).abs();
    return (10 - dist * 2).round();
  }

  void suggestAiMove() {
    if (gameOver) {
      setState(() => aiHint = 'Ván cờ đã kết thúc. Bấm Reset để chơi lại.');
      return;
    }

    final move = chooseAiMove(blackAi: false);
    if (move == null) {
      setState(() => aiHint = 'Không tìm thấy nước đi.');
      return;
    }
    final piece = board[move.fromRow][move.fromCol];
    setState(() {
      aiHint = '$piece ${squareName(move.fromRow, move.fromCol)} → ${squareName(move.toRow, move.toCol)}';
      status = 'AI gợi ý: $aiHint';
    });
  }

  Future<void> aiMove() async {
    if (busy || gameOver) return;
    final move = chooseAiMove(blackAi: true);
    if (move == null) {
      setState(() => status = 'AI không còn nước đi.');
      return;
    }
    await playMove(move, actor: 'AI');
  }

  Future<void> playMove(Move move, {required String actor}) async {
    final piece = board[move.fromRow][move.fromCol];
    final captured = board[move.toRow][move.toCol];
    final capturedKing = captured == '♚' || captured == '♔';

    setState(() {
      busy = true;
      selectedRow = null;
      selectedCol = null;
      status = '$actor đang đi $piece: ${squareName(move.fromRow, move.fromCol)} → ${squareName(move.toRow, move.toCol)}';
    });
    addLog('$actor chọn ${squareName(move.fromRow, move.fromCol)} → ${squareName(move.toRow, move.toCol)}.');

    if (captured.isNotEmpty) {
      await _capturePiece(move.toRow, move.toCol, captured);
    }

    await _movePieceWithRobot(move, piece);

    final missingKingResult = _kingMissingResult();
    final resultText = capturedKing
        ? (captured == '♚' ? 'Người chơi thắng! Vua đen đã bị bắt.' : 'AI thắng! Vua trắng đã bị bắt.')
        : missingKingResult;

    setState(() {
      moveNumber++;
      lastMove = move;
      busy = false;
      if (resultText != null) {
        gameOver = true;
        autoAi = false;
        winnerText = resultText;
        status = 'Ván cờ kết thúc: $resultText';
        addLog('KẾT THÚC: $resultText');
      } else {
        status = '$actor hoàn tất nước đi.';
      }
    });

    unawaited(_uploadMove(
      move: move,
      actor: actor,
      piece: piece,
      captured: captured,
    ));
    unawaited(_uploadGameState(event: resultText == null ? 'move_completed' : 'game_over'));
  }

  String? _kingMissingResult() {
    bool whiteKingAlive = false;
    bool blackKingAlive = false;

    for (final row in board) {
      for (final piece in row) {
        if (piece == '♔') whiteKingAlive = true;
        if (piece == '♚') blackKingAlive = true;
      }
    }

    if (!whiteKingAlive) return 'AI thắng! Vua trắng đã bị bắt.';
    if (!blackKingAlive) return 'Người chơi thắng! Vua đen đã bị bắt.';
    return null;
  }

  Future<void> _capturePiece(int r, int c, String piece) async {
    addLog('Robot phát hiện quân bị ăn $piece tại ${squareName(r, c)}.');
    await _animateArmTo(r.toDouble(), c.toDouble(), lift: 1, grip: 0, steps: 10);
    await _animateArmTo(r.toDouble(), c.toDouble(), lift: 0, grip: 0, steps: 8);
    setState(() => gripper = 1);
    _updateJointValues();
    await Future.delayed(const Duration(milliseconds: 180));
    setState(() {
      hiddenRow = r;
      hiddenCol = c;
      carriedPiece = piece;
    });
    await _animateArmTo(r.toDouble(), c.toDouble(), lift: 1, grip: 1, steps: 8);
    await _animateArmTo(1.1, 8.45, lift: 1, grip: 1, steps: 14);
    await _animateArmTo(1.1, 8.45, lift: 0.1, grip: 1, steps: 6);
    setState(() {
      board[r][c] = '';
      hiddenRow = null;
      hiddenCol = null;
      carriedPiece = null;
      gripper = 0;
    });
    _updateJointValues();
    addLog('Robot đưa quân bị ăn ra khay.');
    await _animateArmTo(1.1, 8.45, lift: 1, grip: 0, steps: 5);
  }

  Future<void> _movePieceWithRobot(Move move, String piece) async {
    addLog('J1 xoay về ${squareName(move.fromRow, move.fromCol)}.');
    await _animateArmTo(move.fromRow.toDouble(), move.fromCol.toDouble(), lift: 1, grip: 0, steps: 12);
    addLog('J2/J3 hạ cánh tay.');
    await _animateArmTo(move.fromRow.toDouble(), move.fromCol.toDouble(), lift: 0, grip: 0, steps: 8);
    addLog('J6 đóng kẹp.');
    setState(() => gripper = 1);
    _updateJointValues();
    await Future.delayed(const Duration(milliseconds: 180));
    setState(() {
      hiddenRow = move.fromRow;
      hiddenCol = move.fromCol;
      carriedPiece = piece;
    });
    addLog('Robot nhấc quân lên.');
    await _animateArmTo(move.fromRow.toDouble(), move.fromCol.toDouble(), lift: 1, grip: 1, steps: 8);
    addLog('Robot di chuyển đến ${squareName(move.toRow, move.toCol)}.');
    await _animateArmTo(move.toRow.toDouble(), move.toCol.toDouble(), lift: 1, grip: 1, steps: 16);
    addLog('Robot hạ quân xuống.');
    await _animateArmTo(move.toRow.toDouble(), move.toCol.toDouble(), lift: 0, grip: 1, steps: 8);
    addLog('J6 mở kẹp, thả quân.');
    setState(() {
      board[move.toRow][move.toCol] = piece;
      board[move.fromRow][move.fromCol] = '';
      hiddenRow = null;
      hiddenCol = null;
      carriedPiece = null;
      gripper = 0;
    });
    _updateJointValues();
    await Future.delayed(const Duration(milliseconds: 160));
    await _animateArmTo(move.toRow.toDouble(), move.toCol.toDouble(), lift: 1, grip: 0, steps: 7);
    await _animateArmTo(6.8, 3.5, lift: 1, grip: 0, steps: 14);
    addLog('Robot trở về vị trí chờ.');
  }

  Future<void> _animateArmTo(
    double row,
    double col, {
    required double lift,
    required double grip,
    required int steps,
  }) async {
    final startRow = armRow;
    final startCol = armCol;
    final startLift = armLift;
    final startGrip = gripper;

    for (int i = 1; i <= steps; i++) {
      final t = _easeInOut(i / steps);
      setState(() {
        armRow = _lerp(startRow, row, t);
        armCol = _lerp(startCol, col, t);
        armLift = _lerp(startLift, lift, t);
        gripper = _lerp(startGrip, grip, t);
        _updateJointValues();
      });
      await Future.delayed(const Duration(milliseconds: 28));
    }
  }

  double _easeInOut(double t) {
    if (t < 0.5) return 2 * t * t;
    return (1 - math.pow(-2 * t + 2, 2) / 2).toDouble();
  }
  double _lerp(double a, double b, double t) => a + (b - a) * t;

  void _updateJointValues() {
    j1 = (35 + armCol * 16).clamp(0, 180);
    j2 = (110 - armLift * 45 + (armRow - 3.5) * 2).clamp(0, 180);
    j3 = (65 + (1 - armLift) * 60 + (armCol - 3.5).abs() * 3).clamp(0, 180);
    j4 = (85 + (armCol - 3.5) * 8).clamp(0, 180);
    j5 = (95 - armLift * 25).clamp(0, 180);
    j6 = 20 + gripper * 58;
  }

  void rotateBoardView(DragUpdateDetails details) {
    if (busy) return;
    setState(() {
      boardYaw = (boardYaw + details.delta.dx / 260).clamp(-0.85, 0.85).toDouble();
      boardPitch = (boardPitch + details.delta.dy / 420).clamp(0.45, 1.05).toDouble();
      status = 'Đang xoay góc nhìn bàn cờ 3D.';
    });
  }

  void resetBoardView() {
    setState(() {
      boardYaw = 0.0;
      boardPitch = 0.72;
      boardZoom = 1.0;
      status = 'Đã đưa góc nhìn bàn cờ về mặc định.';
    });
  }

  void showStatusDialog() {
    showDialog(
      context: context,
      builder: (context) {
        return Dialog(
          backgroundColor: const Color(0xFF0B1220),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
          child: Container(
            width: 440,
            padding: const EdgeInsets.all(22),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.precision_manufacturing_rounded, color: Color(0xFF00F5FF)),
                    SizedBox(width: 10),
                    Text('Trạng thái cánh tay robot 6 trục', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                  ],
                ),
                const SizedBox(height: 18),
                _jointBar('J1 - Đế xoay', j1),
                _jointBar('J2 - Vai', j2),
                _jointBar('J3 - Khuỷu', j3),
                _jointBar('J4 - Cổ tay 1', j4),
                _jointBar('J5 - Cổ tay 2', j5),
                _jointBar('J6 - Kẹp gắp', j6),
                const SizedBox(height: 18),
                const Text('Nhật ký hệ thống', style: TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 8),
                Container(
                  height: 170,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.25),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white.withOpacity(0.08)),
                  ),
                  child: ListView.builder(
                    itemCount: logs.length,
                    itemBuilder: (context, index) => Padding(
                      padding: const EdgeInsets.only(bottom: 7),
                      child: Text(logs[index], style: const TextStyle(color: Color(0xFFBFEFFF), fontSize: 12.5)),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Đóng'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _jointBar(String name, double value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          SizedBox(width: 105, child: Text(name, style: const TextStyle(fontSize: 12.5))),
          Expanded(
            child: LinearProgressIndicator(
              value: value.clamp(0, 180) / 180,
              minHeight: 8,
              borderRadius: BorderRadius.circular(99),
              backgroundColor: Colors.white.withOpacity(0.08),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(width: 44, child: Text('${value.round()}°', textAlign: TextAlign.right)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final compact = width < 950;

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment.topCenter,
            radius: 1.25,
            colors: [Color(0xFF192438), Color(0xFF070B12), Color(0xFF02030A)],
          ),
        ),
        child: SafeArea(
          child: compact
              ? Column(
                  children: [
                    _topBar(),
                    Expanded(child: _arena()),
                    _bottomMenu(),
                  ],
                )
              : Row(
                  children: [
                    Expanded(
                      child: Column(
                        children: [
                          _topBar(),
                          Expanded(child: _arena()),
                        ],
                      ),
                    ),
                    _sideMenu(),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _topBar() {
    return Container(
      margin: const EdgeInsets.fromLTRB(18, 14, 18, 8),
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xFF0A1322).withOpacity(0.88),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withOpacity(0.08)),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.35), blurRadius: 24, offset: const Offset(0, 12))],
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: const Color(0xFF00F5FF).withOpacity(0.12),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFF00F5FF).withOpacity(0.45)),
            ),
            child: const Icon(Icons.precision_manufacturing_rounded, color: Color(0xFF00F5FF), size: 30),
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Robot Chess AI', style: TextStyle(fontSize: 25, fontWeight: FontWeight.w900)),
                SizedBox(height: 3),
                Text('Bàn cờ phối cảnh 3D + cánh tay robot công nghiệp 6 trục', style: TextStyle(color: Color(0xFFAED4EA))),
              ],
            ),
          ),
          _statusPill(gameOver ? 'GAME OVER' : (busy ? 'ROBOT ĐANG CHẠY' : 'READY'), gameOver ? Colors.redAccent : (busy ? Colors.orangeAccent : Colors.greenAccent)),
        ],
      ),
    );
  }

  Widget _arena() {
    return Container(
      margin: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        border: Border.all(color: const Color(0xFF00F5FF).withOpacity(0.16)),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.45), blurRadius: 30, offset: const Offset(0, 18))],
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, constraints.maxHeight);
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) => onArenaTap(details.localPosition, size),
            onPanUpdate: rotateBoardView,
            onDoubleTap: resetBoardView,
            child: CustomPaint(
              painter: RobotChessArenaPainter(
                board: board,
                selectedRow: selectedRow,
                selectedCol: selectedCol,
                lastMove: lastMove,
                hiddenRow: hiddenRow,
                hiddenCol: hiddenCol,
                armRow: armRow,
                armCol: armCol,
                armLift: armLift,
                gripper: gripper,
                carriedPiece: carriedPiece,
                status: status,
                gameOver: gameOver,
                winnerText: winnerText,
                boardYaw: boardYaw,
                boardPitch: boardPitch,
                boardZoom: boardZoom,
              ),
              size: Size.infinite,
            ),
          );
        },
      ),
    );
  }

  Widget _sideMenu() {
    return Container(
      width: 300,
      margin: const EdgeInsets.fromLTRB(0, 14, 18, 18),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF0A1322).withOpacity(0.9),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: Colors.white.withOpacity(0.08)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(Icons.menu_rounded, color: Color(0xFF00F5FF)),
              SizedBox(width: 10),
              Text('Menu điều khiển', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900)),
            ],
          ),
          const SizedBox(height: 16),
          _menuButton('AI gợi ý', Icons.lightbulb_rounded, (busy || gameOver) ? null : suggestAiMove),
          _menuButton('AI đi nước', Icons.smart_toy_rounded, (busy || gameOver) ? null : aiMove),
          _menuButton(autoAi ? 'Auto AI: ON' : 'Auto AI: OFF', Icons.autorenew_rounded, (busy || gameOver) ? null : () => setState(() => autoAi = !autoAi)),
          _menuButton('Trạng thái robot', Icons.precision_manufacturing_rounded, showStatusDialog),
          _menuButton('Reset góc nhìn 3D', Icons.threed_rotation_rounded, busy ? null : resetBoardView),
          _menuButton('Reset bàn cờ', Icons.restart_alt_rounded, busy ? null : resetGame),
          const SizedBox(height: 18),
          _infoCard('Gợi ý AI', aiHint, Icons.auto_awesome_rounded),
          const SizedBox(height: 12),
          _infoCard('Trạng thái', gameOver ? winnerText : (busy ? 'Đang thao tác với quân cờ' : 'Đang chờ lệnh'), Icons.monitor_heart_rounded),
          const SizedBox(height: 12),
          _infoCard('Firebase', widget.firebaseEnabled ? 'Đang gửi dữ liệu lên Firestore' : widget.firebaseStatus, Icons.cloud_upload_rounded),
          const SizedBox(height: 12),
          _infoCard('Nước vừa đi', lastMove == null ? 'Chưa có' : '${squareName(lastMove!.fromRow, lastMove!.fromCol)} → ${squareName(lastMove!.toRow, lastMove!.toCol)}', Icons.route_rounded),
          const SizedBox(height: 16),
          const Text('Log nhanh', style: TextStyle(fontWeight: FontWeight.w900)),
          const SizedBox(height: 8),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.22),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: Colors.white.withOpacity(0.08)),
              ),
              child: ListView.builder(
                itemCount: logs.length,
                itemBuilder: (context, index) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(logs[index], style: const TextStyle(color: Color(0xFFBFEFFF), fontSize: 12)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bottomMenu() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      decoration: BoxDecoration(color: const Color(0xFF0A1322).withOpacity(0.92)),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            _smallButton('AI gợi ý', Icons.lightbulb_rounded, (busy || gameOver) ? null : suggestAiMove),
            _smallButton('AI đi', Icons.smart_toy_rounded, (busy || gameOver) ? null : aiMove),
            _smallButton(autoAi ? 'Auto ON' : 'Auto OFF', Icons.autorenew_rounded, (busy || gameOver) ? null : () => setState(() => autoAi = !autoAi)),
            _smallButton('Trạng thái', Icons.precision_manufacturing_rounded, showStatusDialog),
            _smallButton('Góc nhìn', Icons.threed_rotation_rounded, busy ? null : resetBoardView),
            _smallButton('Reset', Icons.restart_alt_rounded, busy ? null : resetGame),
          ],
        ),
      ),
    );
  }

  Widget _smallButton(String text, IconData icon, VoidCallback? onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilledButton.icon(onPressed: onTap, icon: Icon(icon, size: 18), label: Text(text)),
    );
  }

  Widget _menuButton(String text, IconData icon, VoidCallback? onTap) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: ElevatedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 19),
        label: Text(text),
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF00F5FF).withOpacity(0.12),
          foregroundColor: const Color(0xFF8EFFFF),
          disabledBackgroundColor: Colors.white.withOpacity(0.05),
          disabledForegroundColor: Colors.white.withOpacity(0.35),
          padding: const EdgeInsets.symmetric(vertical: 15),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: const Color(0xFF00F5FF).withOpacity(0.28)),
          ),
        ),
      ),
    );
  }

  Widget _infoCard(String title, String value, IconData icon) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.055),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Colors.white.withOpacity(0.08)),
      ),
      child: Row(
        children: [
          Icon(icon, color: const Color(0xFF00F5FF)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: const TextStyle(color: Color(0xFFAED4EA), fontSize: 12)),
                const SizedBox(height: 4),
                Text(value, style: const TextStyle(fontWeight: FontWeight.w800, color: Color(0xFFE8FCFF))),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusPill(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withOpacity(0.65)),
      ),
      child: Text(text, style: TextStyle(color: color, fontWeight: FontWeight.w900, fontSize: 12)),
    );
  }
}

class RobotChessArenaPainter extends CustomPainter {
  final List<List<String>> board;
  final int? selectedRow;
  final int? selectedCol;
  final Move? lastMove;
  final int? hiddenRow;
  final int? hiddenCol;
  final double armRow;
  final double armCol;
  final double armLift;
  final double gripper;
  final String? carriedPiece;
  final String status;
  final bool gameOver;
  final String winnerText;
  final double boardYaw;
  final double boardPitch;
  final double boardZoom;

  RobotChessArenaPainter({
    required this.board,
    required this.selectedRow,
    required this.selectedCol,
    required this.lastMove,
    required this.hiddenRow,
    required this.hiddenCol,
    required this.armRow,
    required this.armCol,
    required this.armLift,
    required this.gripper,
    required this.carriedPiece,
    required this.status,
    required this.gameOver,
    required this.winnerText,
    required this.boardYaw,
    required this.boardPitch,
    required this.boardZoom,
  });

  @override
  void paint(Canvas canvas, Size size) {
    _drawRoom(canvas, size);
    _drawTable(canvas, size);
    _drawFarRobotBase(canvas, size);
    _drawBoardBase(canvas, size);
    _drawSquares(canvas, size);
    _drawCoordinates(canvas, size);
    _drawPieces(canvas, size);
    _drawSixAxisRobot(canvas, size);
    _drawCarriedPiece(canvas, size);
    _drawStatusOverlay(canvas, size);
    if (gameOver) _drawGameOverOverlay(canvas, size);
  }

  void _drawRoom(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final bg = Paint()
      ..shader = const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0xFF142033), Color(0xFF05070C)],
      ).createShader(rect);
    canvas.drawRect(rect, bg);

    final glow = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0.15, -0.62),
        radius: 0.8,
        colors: [const Color(0xFF00F5FF).withOpacity(0.22), Colors.transparent],
      ).createShader(rect);
    canvas.drawRect(rect, glow);
  }

  void _drawTable(Canvas canvas, Size size) {
    final table = Path()
      ..moveTo(size.width * 0.06, size.height * 0.17)
      ..lineTo(size.width * 0.94, size.height * 0.17)
      ..lineTo(size.width * 1.05, size.height * 0.95)
      ..lineTo(size.width * -0.05, size.height * 0.95)
      ..close();
    canvas.drawPath(
      table,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF2A1B12), Color(0xFF130B07)],
        ).createShader(Offset.zero & size),
    );
    for (int i = 0; i < 20; i++) {
      final y = size.height * (0.19 + i * 0.038);
      canvas.drawLine(
        Offset(size.width * -0.02, y),
        Offset(size.width * 1.02, y + math.sin(i) * 4),
        Paint()
          ..color = Colors.black.withOpacity(0.13)
          ..strokeWidth = 2,
      );
    }
  }

  void _drawFarRobotBase(Canvas canvas, Size size) {
    final base = Offset(size.width * 0.72, size.height * 0.18);
    final shadow = Paint()..color = Colors.black.withOpacity(0.42);
    canvas.drawOval(Rect.fromCenter(center: base + const Offset(0, 18), width: 150, height: 34), shadow);
  }

  void _drawBoardBase(Canvas canvas, Size size) {
    final p = BoardProjector.boardCorners(size, yaw: boardYaw, pitch: boardPitch, zoom: boardZoom);
    final shift = Offset(0, size.height * 0.035);
    final side = Path()
      ..moveTo(p[3].dx, p[3].dy)
      ..lineTo(p[2].dx, p[2].dy)
      ..lineTo((p[2] + shift).dx, (p[2] + shift).dy)
      ..lineTo((p[3] + shift).dx, (p[3] + shift).dy)
      ..close();
    canvas.drawPath(side, Paint()..color = const Color(0xFF1B100A));

    final boardPath = Path()
      ..moveTo(p[0].dx, p[0].dy)
      ..lineTo(p[1].dx, p[1].dy)
      ..lineTo(p[2].dx, p[2].dy)
      ..lineTo(p[3].dx, p[3].dy)
      ..close();
    canvas.drawShadow(boardPath, Colors.black.withOpacity(0.8), 18, true);
    canvas.drawPath(boardPath, Paint()..color = const Color(0xFF1C120C));
  }

  void _drawSquares(Canvas canvas, Size size) {
    for (int r = 0; r < 8; r++) {
      for (int c = 0; c < 8; c++) {
        final path = BoardProjector.cellPath(size, r, c, yaw: boardYaw, pitch: boardPitch, zoom: boardZoom);
        final dark = (r + c).isOdd;
        Color color = dark ? const Color(0xFF271B13) : const Color(0xFFD6C3A2);
        if (selectedRow == r && selectedCol == c) color = const Color(0xFFE6B64D);
        if (lastMove != null &&
            ((lastMove!.fromRow == r && lastMove!.fromCol == c) ||
                (lastMove!.toRow == r && lastMove!.toCol == c))) {
          color = dark ? const Color(0xFF3B6F3E) : const Color(0xFF86C56B);
        }
        canvas.drawPath(path, Paint()..color = color);
        canvas.drawPath(path, Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = Colors.black.withOpacity(0.18));
      }
    }
  }

  void _drawCoordinates(Canvas canvas, Size size) {
    const files = ['a', 'b', 'c', 'd', 'e', 'f', 'g', 'h'];
    for (int c = 0; c < 8; c++) {
      final p = BoardProjector.point(size, 8.16, c + 0.5, yaw: boardYaw, pitch: boardPitch, zoom: boardZoom);
      _drawText(canvas, files[c], p, 15, Colors.white.withOpacity(0.55), FontWeight.w800, align: TextAlign.center);
    }
    for (int r = 0; r < 8; r++) {
      final p = BoardProjector.point(size, r + 0.45, 8.17, yaw: boardYaw, pitch: boardPitch, zoom: boardZoom);
      _drawText(canvas, '${8 - r}', p, 15, Colors.white.withOpacity(0.55), FontWeight.w800, align: TextAlign.center);
    }
  }

  void _drawPieces(Canvas canvas, Size size) {
    for (int r = 0; r < 8; r++) {
      for (int c = 0; c < 8; c++) {
        if (hiddenRow == r && hiddenCol == c) continue;
        final piece = board[r][c];
        if (piece.isEmpty) continue;
        final center = BoardProjector.point(size, r + 0.52, c + 0.5, yaw: boardYaw, pitch: boardPitch, zoom: boardZoom);
        final scale = BoardProjector.depthScale(r + 0.5);
        final white = _isWhitePiece(piece);
        _drawChessPiece3D(canvas, center, piece, white, 49 * scale);
      }
    }
  }

  bool _isWhitePiece(String p) => ['♙', '♖', '♘', '♗', '♕', '♔'].contains(p);

  void _drawChessPiece3D(Canvas canvas, Offset center, String piece, bool white, double sizePx) {
    final baseColor = white ? const Color(0xFFEAD9B7) : const Color(0xFF12100E);
    final edgeColor = white ? const Color(0xFFB99763) : const Color(0xFF030303);
    final highlight = white ? const Color(0xFFFFF6DF) : const Color(0xFF46413A);

    canvas.drawOval(
      Rect.fromCenter(center: center + Offset(5, sizePx * 0.42), width: sizePx * 0.95, height: sizePx * 0.28),
      Paint()..color = Colors.black.withOpacity(0.35),
    );
    canvas.drawOval(
      Rect.fromCenter(center: center + Offset(0, sizePx * 0.29), width: sizePx * 0.86, height: sizePx * 0.26),
      Paint()..color = edgeColor,
    );
    canvas.drawOval(
      Rect.fromCenter(center: center + Offset(0, sizePx * 0.20), width: sizePx * 0.78, height: sizePx * 0.26),
      Paint()
        ..shader = LinearGradient(colors: [highlight, baseColor, edgeColor]).createShader(
          Rect.fromCenter(center: center, width: sizePx, height: sizePx),
        ),
    );

    _drawText(
      canvas,
      piece,
      center + Offset(2, -sizePx * 0.23),
      sizePx * 1.16,
      Colors.black.withOpacity(0.35),
      FontWeight.w900,
      align: TextAlign.center,
    );
    _drawText(
      canvas,
      piece,
      center + Offset(0, -sizePx * 0.27),
      sizePx * 1.16,
      white ? const Color(0xFFFFF2D2) : const Color(0xFF0E0B08),
      FontWeight.w900,
      align: TextAlign.center,
    );
  }

  void _drawSixAxisRobot(Canvas canvas, Size size) {
    final targetBoard = BoardProjector.point(size, armRow + 0.5, armCol + 0.5, yaw: boardYaw, pitch: boardPitch, zoom: boardZoom);
    final tool = targetBoard + Offset(0, -36 - armLift * 104);

    final base = Offset(size.width * 0.785, size.height * 0.185);
    final shoulder = base + Offset(-34, size.height * 0.085);

    final v = tool - shoulder;
    final len = math.max(v.distance, 1.0);
    final n = Offset(-v.dy / len, v.dx / len);

    final elbow = Offset.lerp(shoulder, tool, 0.35)! +
        n * (size.width * 0.075) +
        Offset(-size.width * 0.045, -size.height * (0.105 + armLift * 0.035));
    final wrist1 = Offset.lerp(elbow, tool, 0.56)! + Offset(0, -18 - armLift * 10);
    final wrist2 = Offset.lerp(wrist1, tool, 0.72)! + Offset(8, -8);
    final wrist3 = Offset.lerp(wrist2, tool, 0.86)!;

    const orange = Color(0xFFFF7A1A);
    const orangeLight = Color(0xFFFFA43A);
    const orangeDark = Color(0xFF9B370C);
    const motorDark = Color(0xFF191C22);
    const motorMid = Color(0xFF4A515D);
    const metal = Color(0xFF9AA6B3);
    const cyan = Color(0xFF00F5FF);

    // Ground shadow of the whole industrial robot.
    canvas.drawOval(
      Rect.fromCenter(center: base + const Offset(14, 98), width: 176, height: 42),
      Paint()..color = Colors.black.withOpacity(0.42),
    );

    // Flexible black cable sitting on top of the orange ABB-like arm.
    _drawRobotCable(canvas, [
      base + const Offset(2, -16),
      shoulder + const Offset(-10, -42),
      elbow + const Offset(-18, -34),
      wrist1 + const Offset(2, -26),
      wrist3 + const Offset(4, -20),
    ], cyan);

    _drawIndustrialBase(canvas, base, orange, orangeLight, orangeDark, motorDark);

    _drawIndustrialJoint(canvas, shoulder, 40, orange, orangeLight, orangeDark, 'J2');
    _drawIndustrialJoint(canvas, base + const Offset(0, 25), 31, orange, orangeLight, orangeDark, 'J1');

    _drawArmLink3D(canvas, shoulder, elbow, 31, orange, orangeLight, orangeDark, cyan, label: 'AXIS 2');
    _drawIndustrialJoint(canvas, elbow, 34, orange, orangeLight, orangeDark, 'J3');

    _drawArmLink3D(canvas, elbow, wrist1, 25, orange, orangeLight, orangeDark, cyan, label: 'AXIS 3');
    _drawIndustrialJoint(canvas, wrist1, 25, orange, orangeLight, orangeDark, 'J4');

    _drawArmLink3D(canvas, wrist1, wrist2, 17, motorMid, const Color(0xFFB9C4CF), motorDark, cyan, label: 'WRIST');
    _drawIndustrialJoint(canvas, wrist2, 20, motorMid, const Color(0xFFC7D0DA), motorDark, 'J5');

    _drawArmLink3D(canvas, wrist2, wrist3, 13, metal, const Color(0xFFDCE5EC), motorDark, cyan);
    _drawIndustrialJoint(canvas, wrist3, 15, motorMid, const Color(0xFFC7D0DA), motorDark, 'J6');
    _drawProGripper(canvas, wrist3, tool, gripper, metal, motorDark, cyan);

    // Front brand plate and small bolts for the ABB / industrial feeling.
    _drawNamePlate(canvas, shoulder + const Offset(-22, 8), 'ROBOT-6X');
  }

  void _drawIndustrialBase(
    Canvas canvas,
    Offset base,
    Color orange,
    Color orangeLight,
    Color orangeDark,
    Color motorDark,
  ) {
    final baseBottom = Rect.fromCenter(center: base + const Offset(0, 72), width: 140, height: 44);
    canvas.drawOval(baseBottom.shift(const Offset(7, 8)), Paint()..color = Colors.black.withOpacity(0.35));
    canvas.drawOval(baseBottom, Paint()..color = orangeDark);

    final pedestal = RRect.fromRectAndRadius(
      Rect.fromCenter(center: base + const Offset(0, 48), width: 118, height: 58),
      const Radius.circular(20),
    );
    canvas.drawRRect(pedestal.shift(const Offset(7, 8)), Paint()..color = Colors.black.withOpacity(0.24));
    canvas.drawRRect(
      pedestal,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFFB044), Color(0xFFFF7A1A), Color(0xFF8F3208)],
        ).createShader(pedestal.outerRect),
    );
    canvas.drawOval(
      Rect.fromCenter(center: base + const Offset(0, 19), width: 126, height: 42),
      Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xFFFFD37A), Color(0xFFFF7A1A), Color(0xFF99360B)],
        ).createShader(Rect.fromCenter(center: base, width: 126, height: 48)),
    );
    canvas.drawOval(
      Rect.fromCenter(center: base + const Offset(-18, 10), width: 52, height: 13),
      Paint()..color = Colors.white.withOpacity(0.24),
    );

    _drawBoltRing(canvas, base + const Offset(0, 22), 45, 8, 3.2, motorDark.withOpacity(0.8));
    _drawNamePlate(canvas, base + const Offset(-30, 48), 'ABB STYLE');
  }

  void _drawArmLink3D(
    Canvas canvas,
    Offset a,
    Offset b,
    double radius,
    Color main,
    Color light,
    Color dark,
    Color accent, {
    String? label,
  }) {
    final v = b - a;
    final len = v.distance;
    if (len < 0.1) return;
    final n = Offset(-v.dy / len, v.dx / len);

    final p1 = a + n * radius;
    final p2 = b + n * radius * 0.78;
    final p3 = b - n * radius * 0.78;
    final p4 = a - n * radius;

    final body = Path()
      ..moveTo(p1.dx, p1.dy)
      ..quadraticBezierTo((a + b).dx / 2 + n.dx * radius * 0.22, (a + b).dy / 2 + n.dy * radius * 0.22, p2.dx, p2.dy)
      ..lineTo(p3.dx, p3.dy)
      ..quadraticBezierTo((a + b).dx / 2 - n.dx * radius * 0.22, (a + b).dy / 2 - n.dy * radius * 0.22, p4.dx, p4.dy)
      ..close();

    canvas.drawPath(body.shift(const Offset(8, 11)), Paint()..color = Colors.black.withOpacity(0.30));
    canvas.drawPath(
      body,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [light, main, dark],
          stops: const [0.05, 0.52, 1.0],
        ).createShader(body.getBounds()),
    );
    canvas.drawPath(body, Paint()..style = PaintingStyle.stroke..strokeWidth = 2.2..color = Colors.black.withOpacity(0.40));

    // Upper glossy highlight.
    canvas.drawLine(
      a + n * radius * 0.50 + const Offset(-2, -2),
      b + n * radius * 0.28 + const Offset(-2, -2),
      Paint()
        ..color = Colors.white.withOpacity(0.28)
        ..strokeWidth = math.max(2.5, radius * 0.15)
        ..strokeCap = StrokeCap.round,
    );

    // Lower cyan sensor strip.
    canvas.drawLine(
      a - n * radius * 0.62,
      b - n * radius * 0.45,
      Paint()
        ..color = accent.withOpacity(0.55)
        ..strokeWidth = math.max(2.0, radius * 0.10)
        ..strokeCap = StrokeCap.round,
    );

    // Side panel and visible screw heads.
    final mid = Offset.lerp(a, b, 0.50)!;
    final panelA = Offset.lerp(a, b, 0.28)! + n * radius * 0.08;
    final panelB = Offset.lerp(a, b, 0.72)! + n * radius * 0.08;
    canvas.drawLine(
      panelA,
      panelB,
      Paint()
        ..color = Colors.black.withOpacity(0.22)
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round,
    );
    for (final t in [0.22, 0.42, 0.62, 0.82]) {
      final bolt = Offset.lerp(a, b, t)! - n * radius * 0.42;
      canvas.drawCircle(bolt + const Offset(1.5, 2), radius * 0.105, Paint()..color = Colors.black.withOpacity(0.25));
      canvas.drawCircle(bolt, radius * 0.095, Paint()..color = const Color(0xFF2E3138));
      canvas.drawCircle(bolt + Offset(-radius * 0.025, -radius * 0.025), radius * 0.028, Paint()..color = Colors.white.withOpacity(0.42));
    }

    if (label != null) {
      _drawNamePlate(canvas, mid - n * radius * 0.24, label);
    }
  }

  void _drawIndustrialJoint(
    Canvas canvas,
    Offset center,
    double radius,
    Color main,
    Color light,
    Color dark,
    String label,
  ) {
    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(center + const Offset(7, 9), radius * 1.04, Paint()..color = Colors.black.withOpacity(0.32));

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.38, -0.42),
          radius: 1.05,
          colors: [Colors.white.withOpacity(0.58), light, main, dark],
          stops: const [0.0, 0.22, 0.62, 1.0],
        ).createShader(rect),
    );
    canvas.drawCircle(center, radius, Paint()..style = PaintingStyle.stroke..strokeWidth = 3..color = Colors.black.withOpacity(0.45));
    canvas.drawCircle(center, radius * 0.54, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = Colors.white.withOpacity(0.16));
    canvas.drawCircle(center, radius * 0.34, Paint()..color = const Color(0xFF2B3038));
    canvas.drawCircle(center + Offset(-radius * 0.10, -radius * 0.11), radius * 0.14, Paint()..color = Colors.white.withOpacity(0.14));

    _drawBoltRing(canvas, center, radius * 0.72, 8, math.max(2.2, radius * 0.075), const Color(0xFF25282F));
    _drawText(canvas, label, center + Offset(0, radius + 9), 10, Colors.white.withOpacity(0.68), FontWeight.w900, align: TextAlign.center);
  }

  void _drawProGripper(Canvas canvas, Offset wrist, Offset tool, double close, Color metal, Color motorDark, Color accent) {
    _drawArmLink3D(canvas, wrist, tool, 9.5, metal, const Color(0xFFE2E8F0), motorDark, accent);

    final palm = tool;
    final body = RRect.fromRectAndRadius(Rect.fromCenter(center: palm, width: 36, height: 24), const Radius.circular(8));
    canvas.drawRRect(body.shift(const Offset(4, 5)), Paint()..color = Colors.black.withOpacity(0.30));
    canvas.drawRRect(
      body,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFD8E1EA), Color(0xFF56616D), Color(0xFF16191F)],
        ).createShader(body.outerRect),
    );
    canvas.drawRRect(body, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.8..color = Colors.black.withOpacity(0.5));
    canvas.drawCircle(palm, 6, Paint()..color = accent.withOpacity(0.80));

    final jawOpen = _lerp(34, 14, close);
    final leftA = palm + const Offset(-10, 10);
    final rightA = palm + const Offset(10, 10);
    final leftB = palm + Offset(-jawOpen, 44);
    final rightB = palm + Offset(jawOpen, 44);
    final leftTip = leftB + Offset(8 + close * 7, 16);
    final rightTip = rightB + Offset(-8 - close * 7, 16);

    _drawGripperFinger(canvas, leftA, leftB, leftTip, metal, motorDark, accent);
    _drawGripperFinger(canvas, rightA, rightB, rightTip, metal, motorDark, accent);
  }

  void _drawGripperFinger(Canvas canvas, Offset a, Offset b, Offset tip, Color metal, Color dark, Color accent) {
    final path = Path()
      ..moveTo(a.dx, a.dy)
      ..lineTo(b.dx, b.dy)
      ..lineTo(tip.dx, tip.dy);
    canvas.drawPath(path.shift(const Offset(4, 5)), Paint()..color = Colors.black.withOpacity(0.30)..style = PaintingStyle.stroke..strokeWidth = 10..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round);
    canvas.drawPath(path, Paint()..color = dark..style = PaintingStyle.stroke..strokeWidth = 9..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round);
    canvas.drawPath(path, Paint()..color = metal..style = PaintingStyle.stroke..strokeWidth = 5..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round);
    canvas.drawPath(path, Paint()..color = accent.withOpacity(0.36)..style = PaintingStyle.stroke..strokeWidth = 2.2..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round);
    canvas.drawCircle(tip, 4.5, Paint()..color = accent.withOpacity(0.82));
  }

  void _drawRobotCable(Canvas canvas, List<Offset> points, Color accent) {
    if (points.length < 4) return;
    final path = Path()..moveTo(points[0].dx, points[0].dy);
    path.cubicTo(points[1].dx, points[1].dy, points[2].dx, points[2].dy, points[3].dx, points[3].dy);
    if (points.length > 4) {
      path.quadraticBezierTo(points[3].dx, points[3].dy, points[4].dx, points[4].dy);
    }
    canvas.drawPath(path.shift(const Offset(4, 6)), Paint()..color = Colors.black.withOpacity(0.28)..style = PaintingStyle.stroke..strokeWidth = 9..strokeCap = StrokeCap.round);
    canvas.drawPath(path, Paint()..color = const Color(0xFF111318)..style = PaintingStyle.stroke..strokeWidth = 7..strokeCap = StrokeCap.round);
    canvas.drawPath(path, Paint()..color = accent.withOpacity(0.42)..style = PaintingStyle.stroke..strokeWidth = 2..strokeCap = StrokeCap.round);

    for (final p in [points[1], points[2], points[3]]) {
      final clamp = RRect.fromRectAndRadius(Rect.fromCenter(center: p, width: 18, height: 9), const Radius.circular(4));
      canvas.drawRRect(clamp, Paint()..color = const Color(0xFF2D333C));
      canvas.drawRRect(clamp, Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = Colors.white.withOpacity(0.16));
    }
  }

  void _drawBoltRing(Canvas canvas, Offset center, double radius, int count, double boltSize, Color color) {
    for (int i = 0; i < count; i++) {
      final a = math.pi * 2 * i / count;
      final p = center + Offset(math.cos(a), math.sin(a)) * radius;
      canvas.drawCircle(p + const Offset(1.2, 1.6), boltSize * 1.05, Paint()..color = Colors.black.withOpacity(0.25));
      canvas.drawCircle(p, boltSize, Paint()..color = color);
      canvas.drawCircle(p + Offset(-boltSize * 0.22, -boltSize * 0.20), boltSize * 0.30, Paint()..color = Colors.white.withOpacity(0.35));
    }
  }

  void _drawNamePlate(Canvas canvas, Offset center, String text) {
    final rect = RRect.fromRectAndRadius(Rect.fromCenter(center: center, width: 78, height: 22), const Radius.circular(6));
    canvas.drawRRect(rect.shift(const Offset(2, 3)), Paint()..color = Colors.black.withOpacity(0.25));
    canvas.drawRRect(rect, Paint()..color = const Color(0xFF232832).withOpacity(0.92));
    canvas.drawRRect(rect, Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = Colors.white.withOpacity(0.16));
    _drawText(canvas, text, center + const Offset(0, -6), 9, const Color(0xFFEAFBFF), FontWeight.w900, align: TextAlign.center);
  }

  void _drawCarriedPiece(Canvas canvas, Size size) {
    if (carriedPiece == null) return;
    final targetBoard = BoardProjector.point(size, armRow + 0.5, armCol + 0.5, yaw: boardYaw, pitch: boardPitch, zoom: boardZoom);
    final end = targetBoard + Offset(0, -38 - armLift * 92);
    final center = end + const Offset(0, 41);
    final white = _isWhitePiece(carriedPiece!);
    _drawChessPiece3D(canvas, center, carriedPiece!, white, 43);
  }

  void _drawGameOverOverlay(Canvas canvas, Size size) {
    final rect = Rect.fromCenter(
      center: Offset(size.width * 0.5, size.height * 0.48),
      width: math.min(size.width * 0.62, 560),
      height: 128,
    );

    final shadow = Paint()..color = Colors.black.withOpacity(0.62);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.translate(0, 8), const Radius.circular(24)),
      shadow,
    );

    final bg = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFF2A0B0B), Color(0xFF0B1220)],
      ).createShader(rect);
    canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(24)), bg);

    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(24)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = const Color(0xFFFF6B6B).withOpacity(0.75),
    );

    _drawText(
      canvas,
      'VÁN CỜ KẾT THÚC',
      Offset(rect.center.dx, rect.top + 34),
      22,
      const Color(0xFFFFE5E5),
      FontWeight.w900,
      align: TextAlign.center,
    );
    _drawText(
      canvas,
      winnerText,
      Offset(rect.center.dx, rect.top + 76),
      16,
      const Color(0xFFE8FCFF),
      FontWeight.w800,
      align: TextAlign.center,
    );
    _drawText(
      canvas,
      'Bấm Reset bàn cờ để chơi ván mới',
      Offset(rect.center.dx, rect.top + 104),
      12,
      const Color(0xFFAED4EA),
      FontWeight.w600,
      align: TextAlign.center,
    );
  }

  void _drawStatusOverlay(Canvas canvas, Size size) {
    final rect = RRect.fromRectAndRadius(
      Rect.fromLTWH(size.width * 0.035, size.height * 0.035, math.min(560, size.width * 0.66), 54),
      const Radius.circular(18),
    );
    canvas.drawRRect(rect, Paint()..color = Colors.black.withOpacity(0.42));
    canvas.drawRRect(rect, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.2..color = const Color(0xFF00F5FF).withOpacity(0.25));
    _drawText(canvas, status, Offset(rect.left + 18, rect.top + 9), 14, const Color(0xFFE8FCFF), FontWeight.w800);
    _drawText(
      canvas,
      'Kéo chuột để xoay 3D bàn cờ • Nhấp đúp để reset góc nhìn',
      Offset(rect.left + 18, rect.top + 31),
      11.5,
      const Color(0xFFAED4EA),
      FontWeight.w600,
    );
  }

  double _lerp(double a, double b, double t) => a + (b - a) * t;

  void _drawText(
    Canvas canvas,
    String text,
    Offset offset,
    double fontSize,
    Color color,
    FontWeight weight, {
    TextAlign align = TextAlign.left,
  }) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: TextStyle(fontSize: fontSize, color: color, fontWeight: weight)),
      textDirection: TextDirection.ltr,
      textAlign: align,
    )..layout(maxWidth: 560);
    Offset p = offset;
    if (align == TextAlign.center) p = offset - Offset(painter.width / 2, painter.height / 2);
    painter.paint(canvas, p);
  }

  @override
  bool shouldRepaint(covariant RobotChessArenaPainter oldDelegate) => true;
}

class BoardProjector {
  static List<Offset> boardCorners(
    Size size, {
    double yaw = 0.0,
    double pitch = 0.72,
    double zoom = 1.0,
  }) {
    final double y = yaw.clamp(-0.85, 0.85).toDouble();
    final double p = pitch.clamp(0.45, 1.05).toDouble();
    final double z = zoom.clamp(0.82, 1.18).toDouble();

    final cxTop = size.width * 0.51 + y * size.width * 0.115;
    final cxBottom = size.width * 0.50 - y * size.width * 0.075;

    final topY = size.height * (0.255 + (p - 0.72) * 0.065);
    final bottomY = size.height * (0.835 - (p - 0.72) * 0.095);

    final yawAbs = y.abs();
    final topWidth = size.width * (0.55 - yawAbs * 0.08) * z;
    final bottomWidth = size.width * (0.84 + yawAbs * 0.04) * z;

    // Mô phỏng xoay theo trục Y bằng cách kéo lệch cạnh trên/dưới.
    final twist = y * size.width * 0.055;

    return [
      Offset(cxTop - topWidth / 2 + twist, topY),
      Offset(cxTop + topWidth / 2 + twist, topY),
      Offset(cxBottom + bottomWidth / 2 - twist, bottomY),
      Offset(cxBottom - bottomWidth / 2 - twist, bottomY),
    ];
  }

  static Offset point(
    Size size,
    double row,
    double col, {
    double yaw = 0.0,
    double pitch = 0.72,
    double zoom = 1.0,
  }) {
    final corners = boardCorners(size, yaw: yaw, pitch: pitch, zoom: zoom);
    final tl = corners[0];
    final tr = corners[1];
    final br = corners[2];
    final bl = corners[3];
    final u = col / 8.0;
    final v = row / 8.0;
    final top = Offset.lerp(tl, tr, u)!;
    final bottom = Offset.lerp(bl, br, u)!;
    return Offset.lerp(top, bottom, v)!;
  }

  static Path cellPath(
    Size size,
    int row,
    int col, {
    double yaw = 0.0,
    double pitch = 0.72,
    double zoom = 1.0,
  }) {
    final p1 = point(size, row.toDouble(), col.toDouble(), yaw: yaw, pitch: pitch, zoom: zoom);
    final p2 = point(size, row.toDouble(), col + 1.0, yaw: yaw, pitch: pitch, zoom: zoom);
    final p3 = point(size, row + 1.0, col + 1.0, yaw: yaw, pitch: pitch, zoom: zoom);
    final p4 = point(size, row + 1.0, col.toDouble(), yaw: yaw, pitch: pitch, zoom: zoom);
    return Path()
      ..moveTo(p1.dx, p1.dy)
      ..lineTo(p2.dx, p2.dy)
      ..lineTo(p3.dx, p3.dy)
      ..lineTo(p4.dx, p4.dy)
      ..close();
  }

  static BoardSquare? hitSquare(
    Size size,
    Offset p, {
    double yaw = 0.0,
    double pitch = 0.72,
    double zoom = 1.0,
  }) {
    for (int r = 0; r < 8; r++) {
      for (int c = 0; c < 8; c++) {
        if (cellPath(size, r, c, yaw: yaw, pitch: pitch, zoom: zoom).contains(p)) {
          return BoardSquare(r, c);
        }
      }
    }
    return null;
  }

  static double depthScale(double row) {
    return 0.75 + (row / 7.0) * 0.45;
  }
}

class BoardSquare {
  final int row;
  final int col;
  const BoardSquare(this.row, this.col);
}

class Move {
  final int fromRow;
  final int fromCol;
  final int toRow;
  final int toCol;
  const Move(this.fromRow, this.fromCol, this.toRow, this.toCol);
}
