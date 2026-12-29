import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

import '../../../data/models/reserve/reserve_models.dart';
import '../../../data/services/reserve_service.dart';
import '../../common/widgets/app_network_image.dart';
import '../../common/widgets/centered_empty_state.dart';
import '../../common/widgets/mobile_layout_wrapper.dart';
import '../../health/health_common/health_responsive_scale.dart';
import '../../health/health_common/widgets/health_app_bar.dart';
import '../reserve_common.dart';

/// 병원예약 — nearby.php와 같이 목록 보기와 지도 보기를 한 화면에서 전환한다.
class ReserveListScreen extends StatefulWidget {
  const ReserveListScreen({super.key, this.initialMap = false});

  final bool initialMap;

  @override
  State<ReserveListScreen> createState() => _ReserveListScreenState();
}

class _ReserveListScreenState extends State<ReserveListScreen> {
  final _query = TextEditingController();
  final _mapController = MapController();
  List<ReserveClinic> _items = [];
  List<String> _specialties = [];
  List<String> _regions = [];
  String _sido = '';
  String _specialty = '';
  bool _mapMode = false;
  bool _loading = true;
  String? _error;
  ReserveClinic? _selected;
  LatLng _center = const LatLng(37.5665, 126.9780);
  double? _lat;
  double? _lng;

  @override
  void initState() {
    super.initState();
    _mapMode = widget.initialMap;
    _load();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final filters = await ReserveService.loadFilters();
      final items = await ReserveService.search(
        q: _query.text,
        sido: _sido == '__nearby__' ? '' : _sido,
        specialty: _specialty,
        lat: _lat,
        lng: _lng,
      );
      if (!mounted) return;
      setState(() {
        _regions = filters.regions.keys.toList();
        _specialties = filters.specialties;
        _items = items;
        _selected = items.where((item) => item.hasPoint).isEmpty
            ? (items.isEmpty ? null : items.first)
            : items.firstWhere((item) => item.hasPoint);
        _loading = false;
      });
      final first = items.where((item) => item.hasPoint).toList();
      if (_mapMode && first.isNotEmpty) {
        _mapController.move(LatLng(first.first.lat, first.first.lng), 13);
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _nearby() async {
    final enabled = await Geolocator.isLocationServiceEnabled();
    if (!enabled) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('위치 서비스를 켜 주세요.')),
      );
      return;
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('주변 병원을 찾으려면 위치 권한이 필요합니다.')),
      );
      return;
    }
    final position = await Geolocator.getCurrentPosition();
    _lat = position.latitude;
    _lng = position.longitude;
    _center = LatLng(position.latitude, position.longitude);
    await _load();
  }

  Future<void> _onRegionChanged(String? value) async {
    final next = value ?? '';
    setState(() {
      _sido = next;
      if (next != '__nearby__') {
        _lat = null;
        _lng = null;
      }
    });
    if (next == '__nearby__') {
      await _nearby();
    } else {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return MobileAppLayoutWrapper(
      appBar: const HealthAppBar(title: '병원예약'),
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              healthDp(context, 16),
              healthDp(context, 12),
              healthDp(context, 16),
              healthDp(context, 8),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '나에게 맞는 병원을 찾아보세요',
                  style: TextStyle(
                    fontSize: healthSp(context, 18),
                    fontWeight: FontWeight.w700,
                    color: kReserveText,
                  ),
                ),
                SizedBox(height: healthDp(context, 6)),
                Text(
                  '병원 정보를 확인하고 원하는 일정으로 예약을 신청하세요.',
                  style: TextStyle(
                    fontSize: healthSp(context, 13),
                    color: kReserveMuted,
                  ),
                ),
                SizedBox(height: healthDp(context, 12)),
                TextField(
                  controller: _query,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _load(),
                  decoration: InputDecoration(
                    hintText: '병원명, 지역 또는 진료 검색',
                    isDense: true,
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: IconButton(
                      onPressed: _load,
                      icon: const Icon(Icons.arrow_forward),
                    ),
                    border: OutlineInputBorder(
                      borderRadius:
                          BorderRadius.circular(healthDp(context, 10)),
                    ),
                  ),
                ),
                SizedBox(height: healthDp(context, 8)),
                DropdownButton<String>(
                  isExpanded: true,
                  value: _sido,
                  items: [
                    const DropdownMenuItem(value: '', child: Text('전체 지역')),
                    const DropdownMenuItem(
                      value: '__nearby__',
                      child: Text('내 주변 지역'),
                    ),
                    ..._regions.map(
                      (region) => DropdownMenuItem(
                        value: region,
                        child: Text(region),
                      ),
                    ),
                  ],
                  onChanged: _onRegionChanged,
                ),
                SizedBox(height: healthDp(context, 8)),
                SizedBox(
                  height: healthDp(context, 36),
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      _chip('전체', _specialty.isEmpty, () {
                        setState(() => _specialty = '');
                        _load();
                      }),
                      ..._specialties.map(
                        (item) => _chip(item, _specialty == item, () {
                          setState(() => _specialty = item);
                          _load();
                        }),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: healthDp(context, 8)),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '검색 결과 ${_items.length}곳',
                        style: TextStyle(
                          fontSize: healthSp(context, 13),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    _viewToggle('목록 보기', !_mapMode, () {
                      setState(() => _mapMode = false);
                    }),
                    SizedBox(width: healthDp(context, 6)),
                    _viewToggle('지도 보기', _mapMode, () {
                      setState(() => _mapMode = true);
                    }),
                  ],
                ),
              ],
            ),
          ),
          Expanded(child: _mapMode ? _mapBody() : _listBody()),
        ],
      ),
    );
  }

  Widget _viewToggle(String label, bool selected, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(healthDp(context, 16)),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: healthDp(context, 10),
          vertical: healthDp(context, 6),
        ),
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFFFE4ED) : Colors.white,
          borderRadius: BorderRadius.circular(healthDp(context, 16)),
          border: Border.all(
            color: selected ? kReservePink : kReserveLine,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: healthSp(context, 12),
            color: selected ? kReservePink : kReserveText,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) {
    return Padding(
      padding: EdgeInsets.only(right: healthDp(context, 8)),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        selectedColor: const Color(0xFFFFE4ED),
        labelStyle: TextStyle(
          color: selected ? kReservePink : kReserveText,
          fontSize: healthSp(context, 12),
        ),
        onSelected: (_) => onTap(),
      ),
    );
  }

  Widget _listBody() {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: kReservePink),
      );
    }
    if (_error != null) {
      return CenteredEmptyState(
        message: _error!,
        trailing: [
          TextButton(onPressed: _load, child: const Text('다시 시도')),
        ],
      );
    }
    if (_items.isEmpty) {
      return const CenteredEmptyState(message: '조건에 맞는 병원이 없습니다.');
    }
    return ListView.separated(
      padding: EdgeInsets.all(healthDp(context, 16)),
      itemCount: _items.length,
      separatorBuilder: (_, __) => SizedBox(height: healthDp(context, 12)),
      itemBuilder: (context, index) => _clinicCard(_items[index]),
    );
  }

  Widget _mapBody() {
    final markers = _items.where((item) => item.hasPoint).map((item) {
      final selected = _selected?.id == item.id;
      return Marker(
        point: LatLng(item.lat, item.lng),
        width: 36,
        height: 36,
        child: GestureDetector(
          onTap: () => setState(() => _selected = item),
          child: Icon(
            Icons.location_on,
            color: selected ? kReservePink : const Color(0xFF4A4A4A),
            size: selected ? 36 : 30,
          ),
        ),
      );
    }).toList();

    return Column(
      children: [
        Expanded(
          child: Stack(
            children: [
              FlutterMap(
                mapController: _mapController,
                options: MapOptions(
                  initialCenter: _center,
                  initialZoom: 12,
                ),
                children: [
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.bomiora.app',
                  ),
                  MarkerLayer(markers: markers),
                ],
              ),
              Positioned(
                right: healthDp(context, 12),
                bottom: healthDp(context, 12),
                child: Column(
                  children: [
                    FloatingActionButton.small(
                      heroTag: 'reserve-research',
                      backgroundColor: Colors.white,
                      onPressed: _load,
                      child: const Icon(Icons.refresh, color: kReserveText),
                    ),
                    SizedBox(height: healthDp(context, 8)),
                    FloatingActionButton.small(
                      heroTag: 'reserve-myloc',
                      backgroundColor: Colors.white,
                      onPressed: _nearby,
                      child: const Icon(Icons.my_location, color: kReservePink),
                    ),
                  ],
                ),
              ),
              if (_loading)
                const ColoredBox(
                  color: Color(0x66FFFFFF),
                  child: Center(
                    child: CircularProgressIndicator(color: kReservePink),
                  ),
                ),
            ],
          ),
        ),
        if (_selected != null) _clinicCard(_selected!, compact: true),
      ],
    );
  }

  Widget _clinicCard(ReserveClinic item, {bool compact = false}) {
    return InkWell(
      onTap: () => Navigator.pushNamed(context, '/reserve/${item.id}'),
      child: Container(
        margin:
            compact ? EdgeInsets.all(healthDp(context, 12)) : EdgeInsets.zero,
        padding: EdgeInsets.all(healthDp(context, 12)),
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: kReserveLine),
          borderRadius: BorderRadius.circular(healthDp(context, 12)),
        ),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(healthDp(context, 8)),
              child: item.coverImage.isEmpty
                  ? Container(
                      width: healthDp(context, 72),
                      height: healthDp(context, 72),
                      color: const Color(0xFFF7F7F7),
                      child: const Icon(Icons.local_hospital_outlined),
                    )
                  : AppNetworkImage(
                      url: item.coverImage,
                      width: healthDp(context, 72),
                      height: healthDp(context, 72),
                      fit: BoxFit.cover,
                    ),
            ),
            SizedBox(width: healthDp(context, 12)),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    style: TextStyle(
                      fontSize: healthSp(context, 15),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  SizedBox(height: healthDp(context, 4)),
                  Text(
                    item.fullAddress.isEmpty
                        ? item.regionLabel
                        : item.fullAddress,
                    style: TextStyle(
                      fontSize: healthSp(context, 12),
                      color: kReserveMuted,
                    ),
                  ),
                  if (item.specialty.isNotEmpty)
                    Text(
                      item.specialty.join(' · '),
                      style: TextStyle(
                        fontSize: healthSp(context, 12),
                        color: kReserveMuted,
                      ),
                    ),
                  if (item.distanceKm != null)
                    Text(
                      '${item.distanceKm!.toStringAsFixed(1)}km',
                      style: TextStyle(
                        fontSize: healthSp(context, 12),
                        color: kReservePink,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
