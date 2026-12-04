import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api_client.dart';
import '../../core/web_app_config.dart';
import '../../ui/app_theme.dart';
import '../../ui/mobile_components.dart';
import '../auth/auth_controller.dart';
import '../workspace/workspace_models.dart';
import 'campus_map_models.dart';

/// Native FPT University Da Nang Campus Map & Defense Room Navigator for Mobile.
/// Uses the shared `/api/v1/campus-map/*` backend APIs (zero siloed mock data)
/// and adheres strictly to FAMS AppColors tokens and 320dp@2.0x zero-overlap rules.
class CampusMapScreen extends StatefulWidget {
  const CampusMapScreen({
    super.key,
    required this.auth,
    this.initialRoomCode,
    this.autoNavigate = false,
  });

  final AuthController auth;
  final String? initialRoomCode;
  final bool autoNavigate;

  @override
  State<CampusMapScreen> createState() => _CampusMapScreenState();
}

class _CampusMapScreenState extends State<CampusMapScreen> {
  int _tabIndex = 0; // 0: Phòng của tôi, 1: Sơ đồ & Phòng, 2: Chỉ đường
  bool _loading = true;
  String? _error;

  CampusMyAssignments? _myAssignments;
  List<CampusBuilding> _buildings = const [];
  final Map<String, List<CampusFloor>> _floorsByBuilding = {};
  final Map<String, List<CampusRoomSummary>> _roomsByFloor = {};

  String? _selectedBuildingId;
  String? _selectedFloorId;
  String _searchQuery = '';
  List<Json> _searchResults = const [];
  bool _searching = false;

  String _startNodeId = 'nav-gate-main';
  String _routeProfile = 'fastest';
  String? _targetRoomCode;
  CampusRouteResult? _route;
  bool _loadingRoute = false;

  final _searchCtrl = TextEditingController();

  static const _quickStarts = <(String, String)>[
    ('nav-gate-main', 'Cổng chính'),
    ('nav-alpha-entry', 'Sảnh Alpha'),
    ('nav-gamma-entry', 'Sảnh Gamma'),
    ('nav-alpha-f3-bridge', 'Cầu nối cam T3'),
  ];

  static const _routeProfiles = <(String, String)>[
    ('fastest', 'Nhanh nhất'),
    ('accessible', 'Thang máy'),
    ('covered', 'Mái che'),
  ];

  @override
  void initState() {
    super.initState();
    final isPersonalRole =
        (widget.auth.user?.isStudent ?? false) ||
        (widget.auth.user?.isLecturer ?? false);
    if (!isPersonalRole) _tabIndex = 1;
    unawaited(_bootstrap());
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _bootstrap() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final results = await Future.wait<Object?>([
        widget.auth.request('/api/v1/campus-map/buildings'),
        widget.auth.getJson('/api/v1/campus-map/my-assignments'),
      ]);
      if (!mounted) return;
      final bldgs = recordsOf(results[0]).map(CampusBuilding.fromJson).toList();
      final myAssign = CampusMyAssignments.fromJson(results[1] as Json);
      final firstBldgId = bldgs.isNotEmpty ? bldgs.first.id : null;

      setState(() {
        _buildings = bldgs;
        _myAssignments = myAssign;
        _selectedBuildingId = firstBldgId;
        _targetRoomCode =
            widget.initialRoomCode ?? myAssign.primaryAssignment?.roomCode;
        _loading = false;
      });

      if (firstBldgId != null) {
        await _loadFloors(firstBldgId);
      }

      if (widget.initialRoomCode != null &&
          widget.initialRoomCode!.trim().isNotEmpty) {
        if (widget.autoNavigate) {
          await _navigateToRoom(widget.initialRoomCode!.trim());
        } else {
          await _openRoomDetail(widget.initialRoomCode!.trim());
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error =
            e is ApiException && (e.statusCode == 404 || e.statusCode == 501)
            ? 'Tính năng Bản đồ Campus đang được đồng bộ trên máy chủ. Vui lòng thử lại sau.'
            : errorText(e);
        _loading = false;
      });
    }
  }

  Future<void> _loadFloors(String buildingId) async {
    try {
      final raw = await widget.auth.request(
        '/api/v1/campus-map/buildings/${Uri.encodeComponent(buildingId)}/floors',
      );
      if (!mounted) return;
      final floors = recordsOf(raw).map(CampusFloor.fromJson).toList();
      final defaultFloor = floors.firstWhere(
        (f) => f.myAssignedCount > 0,
        orElse: () => floors.firstWhere(
          (f) => f.floorNumber == 3,
          orElse: () => floors.first,
        ),
      );
      setState(() {
        _floorsByBuilding[buildingId] = floors;
        _selectedBuildingId = buildingId;
        _selectedFloorId = defaultFloor.id;
      });
      await _loadFloorRooms(defaultFloor.id);
    } catch (_) {
      // Keep UI responsive on transient floor load failure.
    }
  }

  Future<void> _loadFloorRooms(String floorId) async {
    try {
      final raw = await widget.auth.request(
        '/api/v1/campus-map/floors/${Uri.encodeComponent(floorId)}/rooms',
      );
      if (!mounted) return;
      final rooms = recordsOf(raw).map(CampusRoomSummary.fromJson).toList();
      setState(() {
        _roomsByFloor[floorId] = rooms;
        _selectedFloorId = floorId;
      });
    } catch (_) {}
  }

  Future<void> _runSearch(String query) async {
    final trimmed = query.trim();
    setState(() => _searchQuery = trimmed);
    if (trimmed.length < 2) {
      setState(() {
        _searchResults = const [];
        _searching = false;
      });
      return;
    }
    setState(() => _searching = true);
    try {
      final raw = await widget.auth.request(
        '/api/v1/campus-map/rooms/search?q=${Uri.encodeQueryComponent(trimmed)}',
      );
      if (!mounted) return;
      setState(() {
        _searchResults = recordsOf(raw);
        _searching = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _searching = false);
    }
  }

  Future<void> _navigateToRoom(String roomCode) async {
    setState(() {
      _targetRoomCode = roomCode;
      _tabIndex = 2;
      _loadingRoute = true;
    });
    try {
      final qs = Uri(
        queryParameters: {
          'startNodeId': _startNodeId,
          'targetRoomId': roomCode,
          'routeProfile': _routeProfile,
          'algorithm': 'astar',
        },
      ).query;
      final res = await widget.auth.getJson(
        '/api/v1/campus-map/navigation?$qs',
      );
      if (!mounted) return;
      final rawRoute = res['route'];
      setState(() {
        _route = rawRoute is Json ? CampusRouteResult.fromJson(rawRoute) : null;
        _loadingRoute = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loadingRoute = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Không thể tính đường đi: ${errorText(e)}')),
      );
    }
  }

  Future<void> _openRoomDetail(String roomCode) async {
    if (!mounted) return;
    final requestedNavRoom = await Navigator.push<String>(
      context,
      MaterialPageRoute<String>(
        builder: (_) =>
            CampusRoomDetailScreen(auth: widget.auth, roomCode: roomCode),
      ),
    );
    if (requestedNavRoom != null && requestedNavRoom.isNotEmpty && mounted) {
      await _navigateToRoom(requestedNavRoom);
    }
  }

  Future<void> _openWeb3DMap([String? roomCode]) async {
    final path = roomCode != null && roomCode.trim().isNotEmpty
        ? '/campus-map?roomCode=${Uri.encodeQueryComponent(roomCode.trim())}&navigate=true'
        : '/campus-map';
    final uri = resolveWebAppUri(path);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Bản đồ Campus FPT',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: 'Mở Bản đồ 3D trên Web',
            icon: const Icon(Icons.open_in_new_outlined),
            onPressed: () => unawaited(_openWeb3DMap(_targetRoomCode)),
          ),
          IconButton(
            tooltip: 'Làm mới',
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : () => unawaited(_bootstrap()),
          ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(
                child: AipmsMascotLoader(
                  message: 'Đang đồng bộ sơ đồ & lịch phòng AI-PMS…',
                ),
              )
            : _error != null
            ? Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: _CampusCard(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Không tải được Bản đồ Campus',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: AppColors.text,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          _error!,
                          style: const TextStyle(
                            fontSize: 14,
                            color: AppColors.textSoft,
                          ),
                        ),
                        const SizedBox(height: 14),
                        FilledButton(
                          onPressed: () => unawaited(_bootstrap()),
                          child: const Text('Thử lại'),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            : Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                    child: HorizontalChoices(
                      children: [
                        ChoiceChip(
                          label: const Text('Phòng của tôi'),
                          selected: _tabIndex == 0,
                          onSelected: (_) => setState(() => _tabIndex = 0),
                        ),
                        ChoiceChip(
                          label: const Text('Sơ đồ & Phòng'),
                          selected: _tabIndex == 1,
                          onSelected: (_) => setState(() => _tabIndex = 1),
                        ),
                        ChoiceChip(
                          label: const Text('Chỉ đường'),
                          selected: _tabIndex == 2,
                          onSelected: (_) => setState(() => _tabIndex = 2),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1, color: AppColors.border),
                  Expanded(
                    child: switch (_tabIndex) {
                      0 => _buildMyRoomsTab(),
                      1 => _buildExploreTab(),
                      _ => _buildNavigationTab(),
                    },
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildMyRoomsTab() {
    final data = _myAssignments;
    final items = data?.assignments ?? const <CampusMyAssignmentItem>[];
    return RefreshIndicator(
      onRefresh: _bootstrap,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          NavyHeroCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const StatusBadge(
                  'Đại học FPT Đà Nẵng',
                  tone: StatusTone.primary,
                ),
                const SizedBox(height: 10),
                const Text(
                  'Phòng bảo vệ & thẩm định của bạn',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: AppColors.onNavy,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  items.isNotEmpty
                      ? 'Đồng bộ trực tiếp từ lịch xếp phòng AI-PMS.'
                      : 'Xếp phòng là tùy chọn — bạn luôn có thể khám phá sơ đồ và chỉ đường tới bất kỳ phòng nào.',
                  style: const TextStyle(
                    fontSize: 13,
                    height: 1.45,
                    color: AppColors.onNavyMuted,
                  ),
                ),
              ],
            ),
          ),
          if (data?.teamCode != null) ...[
            const SizedBox(height: 12),
            _CampusCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${data!.teamCode}${data.teamName != null ? ' · ${data.teamName}' : ''}',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.text,
                    ),
                  ),
                  if (data.projectTitle != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      '${data.projectCode ?? ''}: ${data.projectTitle}',
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textSoft,
                      ),
                    ),
                  ],
                  if (data.supervisorName != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      'GV hướng dẫn: ${data.supervisorName}',
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          if (items.isEmpty)
            _CampusCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Chưa có phòng được phân công',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.text,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Khi Bộ môn xếp phòng trên Room Planner, phòng của bạn sẽ tự động hiển thị tại đây.',
                    style: TextStyle(fontSize: 13, color: AppColors.textSoft),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: () => setState(() => _tabIndex = 1),
                        icon: const Icon(Icons.map_outlined),
                        label: const Text('Khám phá sơ đồ'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => setState(() => _tabIndex = 2),
                        icon: const Icon(Icons.directions_walk_outlined),
                        label: const Text('Thử chỉ đường'),
                      ),
                    ],
                  ),
                ],
              ),
            )
          else
            for (final item in items) ...[
              _CampusCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        StatusBadge(item.roomCode, tone: StatusTone.info),
                        StatusBadge(item.gateLabel, tone: StatusTone.primary),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${item.projectCode} — ${item.projectTitle}',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: AppColors.text,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${item.buildingName} · Tầng ${item.floorNumber}',
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textSoft,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${displayDate(item.date)} · ${item.startTime} – ${item.endTime}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary,
                      ),
                    ),
                    if (item.committeeName != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Hội đồng: ${item.committeeName}',
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: () =>
                              unawaited(_navigateToRoom(item.roomCode)),
                          icon: const Icon(Icons.navigation_outlined),
                          label: const Text('Chỉ đường'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () =>
                              unawaited(_openRoomDetail(item.roomCode)),
                          icon: const Icon(Icons.meeting_room_outlined),
                          label: const Text('Chi tiết phòng'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }

  Widget _buildExploreTab() {
    final floors = _selectedBuildingId != null
        ? (_floorsByBuilding[_selectedBuildingId!] ?? const <CampusFloor>[])
        : const <CampusFloor>[];
    final currentFloor = floors
        .where((f) => f.id == _selectedFloorId)
        .cast<CampusFloor?>()
        .firstOrNull;
    final rooms = _selectedFloorId != null
        ? (_roomsByFloor[_selectedFloorId!] ?? const <CampusRoomSummary>[])
        : const <CampusRoomSummary>[];

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          controller: _searchCtrl,
          onChanged: (v) => unawaited(_runSearch(v)),
          decoration: InputDecoration(
            hintText: 'Tìm mã phòng (VD: AL-301, GM-202)...',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _searchQuery.isNotEmpty
                ? IconButton(
                    tooltip: 'Xóa tìm kiếm',
                    icon: const Icon(Icons.close),
                    onPressed: () {
                      _searchCtrl.clear();
                      unawaited(_runSearch(''));
                    },
                  )
                : null,
          ),
        ),
        if (_searching) ...[
          const SizedBox(height: 8),
          const LinearProgressIndicator(),
        ],
        if (_searchResults.isNotEmpty) ...[
          const SizedBox(height: 10),
          _CampusCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Kết quả tìm kiếm (${_searchResults.length})',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 8),
                for (final hit in _searchResults.take(8))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${textOf(hit, 'code', '')} · ${textOf(hit, 'name', '')}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${textOf(hit, 'buildingName', '')} · Tầng ${hit['floorNumber'] ?? ''}',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () =>
                        unawaited(_openRoomDetail(textOf(hit, 'code', ''))),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        HorizontalChoices(
          children: [
            for (final b in _buildings)
              ChoiceChip(
                label: Text('${b.code} (${b.designFloorCount}T)'),
                selected: _selectedBuildingId == b.id,
                onSelected: (_) => unawaited(_loadFloors(b.id)),
              ),
          ],
        ),
        if (floors.isNotEmpty) ...[
          const SizedBox(height: 8),
          HorizontalChoices(
            children: [
              for (final f in floors)
                ChoiceChip(
                  label: Text(
                    f.myAssignedCount > 0
                        ? 'T${f.floorNumber} ★'
                        : 'T${f.floorNumber}',
                  ),
                  selected: _selectedFloorId == f.id,
                  onSelected: (_) => unawaited(_loadFloorRooms(f.id)),
                ),
            ],
          ),
        ],
        if (currentFloor != null) ...[
          const SizedBox(height: 12),
          _CampusCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  currentFloor.name,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.text,
                  ),
                ),
                const SizedBox(height: 10),
                AspectRatio(
                  aspectRatio: 1.35,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: AppColors.background,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: CustomPaint(
                        painter: _FloorPlan2DPainter(
                          floor: currentFloor,
                          rooms: rooms,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),
        for (final room in rooms) ...[
          _CampusCard(
            child: InkWell(
              onTap: () => unawaited(_openRoomDetail(room.code)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        room.code,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppColors.text,
                        ),
                      ),
                      StatusBadge(room.status.labelVi, tone: room.status.tone),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    room.name,
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textSoft,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${roomTypeLabel(room.roomType)} · ${room.capacity} chỗ',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }

  Widget _buildNavigationTab() {
    final route = _route;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _CampusCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Điểm xuất phát',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textMuted,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in _quickStarts)
                    ChoiceChip(
                      label: Text(s.$2),
                      selected: _startNodeId == s.$1,
                      onSelected: (_) {
                        setState(() => _startNodeId = s.$1);
                        if (_targetRoomCode != null) {
                          unawaited(_navigateToRoom(_targetRoomCode!));
                        }
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'Chế độ chỉ đường',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.textMuted,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final p in _routeProfiles)
                    ChoiceChip(
                      label: Text(p.$2),
                      selected: _routeProfile == p.$1,
                      onSelected: (_) {
                        setState(() => _routeProfile = p.$1);
                        if (_targetRoomCode != null) {
                          unawaited(_navigateToRoom(_targetRoomCode!));
                        }
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                _targetRoomCode != null ? 'Đích đến: Phòng $_targetRoomCode' : 'Chọn một phòng ở tab Sơ đồ hoặc Phòng của tôi để bắt đầu chỉ đường.',
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                ),
              ),
              if (_targetRoomCode != null) ...[
                const SizedBox(height: 10),
                FilledButton.icon(
                  onPressed: _loadingRoute
                      ? null
                      : () => unawaited(_navigateToRoom(_targetRoomCode!)),
                  icon: const Icon(Icons.directions_walk_outlined),
                  label: const Text('Tính lại tuyến đường'),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (_loadingRoute)
          const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: CircularProgressIndicator(),
            ),
          )
        else if (route != null && route.found) ...[
          NavyHeroCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    StatusBadge(
                      '${route.totalDistanceM.toStringAsFixed(1)} m',
                      tone: StatusTone.primary,
                    ),
                    StatusBadge(
                      route.estimatedMinutes > 0
                          ? '${route.estimatedMinutes} phút ${route.estimatedSeconds % 60} giây'
                          : '${route.estimatedSeconds} giây',
                      tone: StatusTone.info,
                    ),
                    if (route.usedSkybridge)
                      const StatusBadge(
                        'Qua Cầu nối cam T3',
                        tone: StatusTone.warning,
                      ),
                    if (route.usedElevator)
                      const StatusBadge(
                        'Dùng thang máy',
                        tone: StatusTone.success,
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  '${route.startNodeLabel ?? 'Xuất phát'} → ${route.targetNodeLabel ?? _targetRoomCode ?? ''}',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.onNavy,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          _CampusCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Hướng dẫn chi tiết (${route.steps.length} bước)',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.text,
                  ),
                ),
                const SizedBox(height: 10),
                for (final step in route.steps) ...[
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 26,
                          height: 26,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: AppColors.primarySoft,
                            borderRadius: BorderRadius.circular(13),
                            border: Border.all(
                              color: AppColors.attentionBorder,
                            ),
                          ),
                          child: Text(
                            '${step.stepNumber}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                step.instruction,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.text,
                                ),
                              ),
                              if (step.distanceFromPrevM > 0)
                                Text(
                                  '${step.distanceFromPrevM.toStringAsFixed(1)} m',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textMuted,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ] else if (route != null && !route.found)
          _CampusCard(
            child: Text(
              route.reason ?? 'Không tìm thấy tuyến đường khả dụng.',
              style: const TextStyle(fontSize: 14, color: AppColors.danger),
            ),
          ),
      ],
    );
  }
}

class CampusRoomDetailScreen extends StatefulWidget {
  const CampusRoomDetailScreen({
    super.key,
    required this.auth,
    required this.roomCode,
  });

  final AuthController auth;
  final String roomCode;

  @override
  State<CampusRoomDetailScreen> createState() => _CampusRoomDetailScreenState();
}

class _CampusRoomDetailScreenState extends State<CampusRoomDetailScreen> {
  bool _loading = true;
  String? _error;
  CampusRoomDetail? _detail;
  final Map<String, CampusAttendanceRoster> _rosters = {};
  bool _marking = false;
  bool _reportingEquipment = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final json = await widget.auth.getJson(
        '/api/v1/campus-map/rooms/${Uri.encodeComponent(widget.roomCode)}',
      );
      if (!mounted) return;
      final detail = CampusRoomDetail.fromJson(json);
      setState(() {
        _detail = detail;
        _loading = false;
      });
      for (final s in detail.sessions.where((x) => x.projectId > 0)) {
        unawaited(_loadAttendance(s));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error =
            e is ApiException && (e.statusCode == 404 || e.statusCode == 501)
            ? 'Tính năng Bản đồ Campus đang được đồng bộ trên máy chủ. Vui lòng thử lại sau.'
            : errorText(e);
        _loading = false;
      });
    }
  }

  Future<void> _loadAttendance(CampusSessionCard session) async {
    try {
      final raw = await widget.auth.getJson(
        '/api/v1/campus-map/sessions/${Uri.encodeComponent(session.sessionKind)}/${session.sessionId}/attendance',
      );
      if (!mounted) return;
      setState(() {
        _rosters[session.sessionKey] = CampusAttendanceRoster.fromJson(raw);
      });
    } catch (_) {
      // Non-participants cleanly omit attendance roster.
    }
  }

  Future<void> _markAttendance(
    CampusSessionCard session,
    int userId,
    String attendeeType,
    String status,
  ) async {
    setState(() => _marking = true);
    try {
      final raw = await widget.auth.request(
        '/api/v1/campus-map/sessions/${Uri.encodeComponent(session.sessionKind)}/${session.sessionId}/attendance',
        method: 'PUT',
        body: {
          'entries': [
            {'userId': userId, 'attendeeType': attendeeType, 'status': status},
          ],
        },
      );
      if (!mounted) return;
      if (raw is Json) {
        setState(() {
          _rosters[session.sessionKey] = CampusAttendanceRoster.fromJson(raw);
        });
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Đã cập nhật điểm danh tại phòng.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(errorText(e))));
    } finally {
      if (mounted) setState(() => _marking = false);
    }
  }

  Future<void> _reportEquipmentBroken(int equipmentId, String name) async {
    setState(() => _reportingEquipment = true);
    try {
      await widget.auth.request(
        '/api/v1/campus-map/rooms/${Uri.encodeComponent(widget.roomCode)}/equipment/$equipmentId',
        method: 'PATCH',
        body: {
          'status': 'BROKEN',
          'notes': 'Báo lỗi thiết bị từ Mobile AI-PMS',
        },
      );
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Đã báo lỗi thiết bị "$name".')));
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(errorText(e))));
    } finally {
      if (mounted) setState(() => _reportingEquipment = false);
    }
  }

  Future<void> _openWeb3D() async {
    final uri = resolveWebAppUri(
      '/campus-map?roomCode=${Uri.encodeQueryComponent(widget.roomCode)}&navigate=true',
    );
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Phòng ${widget.roomCode}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: 'Mở 3D trên Web',
            icon: const Icon(Icons.open_in_new_outlined),
            onPressed: () => unawaited(_openWeb3D()),
          ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null || detail == null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: _CampusCard(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error ?? 'Không tìm thấy phòng.'),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: () => unawaited(_load()),
                          child: const Text('Thử lại'),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _CampusCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            StatusBadge(
                              detail.summary.status.labelVi,
                              tone: detail.summary.status.tone,
                            ),
                            StatusBadge(
                              detail.equipmentReady
                                  ? 'Sẵn sàng thiết bị'
                                  : 'Có cảnh báo thiết bị',
                              tone: detail.equipmentReady
                                  ? StatusTone.success
                                  : StatusTone.danger,
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          detail.summary.name,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                            color: AppColors.text,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${detail.buildingName} · Tầng ${detail.summary.floorNumber} · ${detail.summary.capacity} chỗ · ${roomTypeLabel(detail.summary.roomType)}',
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textSoft,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            FilledButton.icon(
                              onPressed: () =>
                                  Navigator.pop(context, detail.summary.code),
                              icon: const Icon(Icons.navigation_outlined),
                              label: const Text('Chỉ đường đến đây'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => unawaited(_openWeb3D()),
                              icon: const Icon(Icons.view_in_ar_outlined),
                              label: const Text('Xem 3D Web'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (detail.equipmentIssues.isNotEmpty) ...[
                    _CampusCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Cảnh báo kỹ thuật / thiết bị',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: AppColors.danger,
                            ),
                          ),
                          const SizedBox(height: 6),
                          for (final issue in detail.equipmentIssues)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: Text(
                                '• $issue',
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: AppColors.textSoft,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  Text(
                    'Lịch bảo vệ & thẩm định (${detail.sessions.length})',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: AppColors.text,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (detail.sessions.isEmpty)
                    const _CampusCard(
                      child: Text(
                        'Chưa có lịch bảo vệ hoặc thẩm định tại phòng này.',
                        style: TextStyle(
                          fontSize: 13,
                          color: AppColors.textSoft,
                        ),
                      ),
                    )
                  else
                    for (final s in detail.sessions) ...[
                      _buildSessionCard(s),
                      const SizedBox(height: 10),
                    ],
                  if (detail.equipment.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Thiết bị trong phòng (${detail.equipment.length})',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppColors.text,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final eq in detail.equipment) ...[
                      _buildEquipmentCard(detail, eq),
                      const SizedBox(height: 8),
                    ],
                  ],
                  if (detail.images.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Hình ảnh phòng (${detail.images.length})',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: AppColors.text,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final img in detail.images) ...[
                      _CampusCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  img.caption.isNotEmpty
                                      ? img.caption
                                      : 'Ảnh phòng ${detail.summary.code}',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: AppColors.text,
                                  ),
                                ),
                                if (img.is360Equirectangular)
                                  const StatusBadge(
                                    '360°',
                                    tone: StatusTone.primary,
                                  ),
                                StatusBadge(
                                  img.verificationStatus == 'verified'
                                      ? 'Thực tế'
                                      : 'Tham chiếu',
                                  tone: img.verificationStatus == 'verified'
                                      ? StatusTone.success
                                      : StatusTone.neutral,
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Góc chụp: ${img.cameraAngle}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ],
                ],
              ),
      ),
    );
  }

  Widget _buildEquipmentCard(CampusRoomDetail detail, Json eq) {
    final id = (eq['id'] as num?)?.toInt() ?? 0;
    final name = textOf(eq, 'name', 'Thiết bị');
    final qty = (eq['quantity'] as num?)?.toInt() ?? 1;
    final status = textOf(eq, 'status', 'WORKING');
    final notes = textOf(eq, 'notes', '');
    return _CampusCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                '$name ×$qty',
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                ),
              ),
              StatusBadge(
                equipmentStatusLabel(status),
                tone: equipmentStatusTone(status),
              ),
            ],
          ),
          if (notes.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              notes,
              style: const TextStyle(fontSize: 12, color: AppColors.textSoft),
            ),
          ],
          if (detail.canReportEquipment && id > 0 && status != 'BROKEN') ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _reportingEquipment
                  ? null
                  : () => unawaited(_reportEquipmentBroken(id, name)),
              icon: const Icon(Icons.report_problem_outlined, size: 16),
              label: const Text('Báo lỗi thiết bị'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSessionCard(CampusSessionCard s) {
    final roster = _rosters[s.sessionKey];
    return _CampusCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              StatusBadge(s.gateLabel, tone: StatusTone.primary),
              StatusBadge(
                '${s.startTime} – ${s.endTime}',
                tone: StatusTone.info,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${s.projectCode} — ${s.projectTitle}',
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.text,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            displayDate(s.date),
            style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
          if (s.teamCode != null) ...[
            const SizedBox(height: 8),
            Text(
              'Nhóm: ${s.teamCode}${s.teamName != null ? ' — ${s.teamName}' : ''}',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.text,
              ),
            ),
          ],
          if (s.committeeName != null || s.evaluators.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              s.committeeName ?? 'Hội đồng chấm',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.text,
              ),
            ),
            const SizedBox(height: 4),
            for (final ev in s.evaluators)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  '• ${textOf(ev, 'fullName', '')} (${councilRoleLabel(ev['role'] as String?)})',
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textSoft,
                  ),
                ),
              ),
          ],
          if (roster != null) ...[
            const Divider(height: 20, color: AppColors.border),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                const Text(
                  'Điểm danh tại phòng',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                    color: AppColors.text,
                  ),
                ),
                StatusBadge(
                  roster.quorumMet
                      ? 'Đủ Hội đồng (${roster.presentCouncil}/${roster.totalCouncil})'
                      : 'Chờ Hội đồng (${roster.presentCouncil}/${roster.quorumRequired})',
                  tone: roster.quorumMet
                      ? StatusTone.success
                      : StatusTone.warning,
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final att in [
              ...roster.councilAttendees,
              ...roster.studentAttendees,
            ]) ...[
              _buildAttendeeRow(s, roster.canMarkAttendance, att),
              const SizedBox(height: 6),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildAttendeeRow(CampusSessionCard session, bool canMark, Json att) {
    final uid = (att['userId'] as num?)?.toInt() ?? 0;
    final status = textOf(att, 'status', 'PENDING');
    final note = textOf(att, 'note', '');
    final checkedIn = formatCheckInClock(att['checkedInAt'] as String?);
    final roleHint = att['councilRole'] is String
        ? councilRoleLabel(att['councilRole'] as String)
        : textOf(att, 'studentCode', 'Sinh viên');
    final attendeeType = textOf(att, 'attendeeType', 'STUDENT');

    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                textOf(att, 'fullName', ''),
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                ),
              ),
              StatusBadge(
                attendanceStatusLabel(status),
                tone: attendanceStatusTone(status),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            checkedIn.isNotEmpty ? '$roleHint · $checkedIn' : roleHint,
            style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
          if (note.isNotEmpty && note != '—') ...[
            const SizedBox(height: 3),
            Text(
              note,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppColors.danger,
              ),
            ),
          ],
          if (canMark && uid > 0) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final opt in const [
                  ('PRESENT', 'Có mặt'),
                  ('LATE', 'Muộn'),
                  ('ABSENT', 'Vắng'),
                ])
                  ChoiceChip(
                    label: Text(opt.$2),
                    selected: status == opt.$1,
                    onSelected: _marking
                        ? null
                        : (_) => unawaited(
                            _markAttendance(session, uid, attendeeType, opt.$1),
                          ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _CampusCard extends StatelessWidget {
  const _CampusCard({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AppColors.border),
    ),
    child: child,
  );
}

class _FloorPlan2DPainter extends CustomPainter {
  const _FloorPlan2DPainter({required this.floor, required this.rooms});

  final CampusFloor floor;
  final List<CampusRoomSummary> rooms;

  @override
  void paint(Canvas canvas, Size size) {
    final pad = 14.0;
    final scaleX = (size.width - pad * 2) / (floor.slabW + 4);
    final scaleY = (size.height - pad * 2) / (floor.slabD + 4);
    final scale = scaleX < scaleY ? scaleX : scaleY;
    final cx = size.width / 2;
    final cy = size.height / 2;

    final slabRect = Rect.fromCenter(
      center: Offset(cx, cy),
      width: floor.slabW * scale,
      height: floor.slabD * scale,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(slabRect, const Radius.circular(8)),
      Paint()..color = AppColors.surface,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(slabRect, const Radius.circular(8)),
      Paint()
        ..color = AppColors.borderStrong
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );

    if (floor.hasAtrium) {
      final atrium = Rect.fromCenter(
        center: Offset(cx, cy),
        width: 9.2 * scale,
        height: 9.2 * scale,
      );
      canvas.drawRect(atrium, Paint()..color = AppColors.surfaceMuted);
    }

    for (final room in rooms) {
      final rect = Rect.fromCenter(
        center: Offset(cx + room.posX * scale, cy + room.posZ * scale),
        width: room.width * scale,
        height: room.depth * scale,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(4)),
        Paint()..color = room.status.mapFillColor,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(4)),
        Paint()
          ..color = room.status.mapBorderColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4,
      );

      final tp = TextPainter(
        text: TextSpan(
          text: room.code,
          style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w700,
            color: AppColors.text,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: rect.width);
      tp.paint(
        canvas,
        Offset(rect.center.dx - tp.width / 2, rect.center.dy - tp.height / 2),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FloorPlan2DPainter oldDelegate) =>
      oldDelegate.floor.id != floor.id || oldDelegate.rooms != rooms;
}
