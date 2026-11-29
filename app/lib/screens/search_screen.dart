import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../l10n/lang.dart';
import '../nav/saved_places.dart';
import '../nav/search.dart';

/// Type a place, street, category or coordinates; pick one to plan a route there.
/// Home, Work and favourites sit at the top; the star on a result saves it.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, required this.search, required this.saved, this.lon = 31.37, this.lat = 30.05});
  final PlaceSearch search;
  final SavedPlaces saved;
  final double lon, lat;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _ctrl = TextEditingController();
  Timer? _debounce;
  List<Place> _local = const [], _online = const [], _recent = const [];
  Category? _category;
  bool _loadingOnline = false;
  int _seq = 0;
  List<SavedPlace> _saved = const [];

  /// While set ('home', 'work' or 'fav'), picking a result saves it there instead of driving.
  String? _assign;
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    widget.search.recent().then((r) {
      if (mounted) setState(() => _recent = r);
    });
    _reloadSaved();
  }

  Future<void> _reloadSaved() async {
    final s = await widget.saved.all();
    if (mounted) setState(() => _saved = s);
  }

  SavedPlace? _slot(String s) {
    for (final p in _saved) {
      if (p.slot == s) return p;
    }
    return null;
  }

  void _startAssign(String slot) {
    setState(() => _assign = slot);
    _ctrl.clear();
    _changed('');
    _focus.requestFocus();
  }

  Future<void> _saveTo(String slot, Place p) async {
    String? label;
    if (slot == 'fav') {
      label = await _askName(p.name);
      if (label == null) return;
    }
    await widget.saved.save(slot, p, label: label);
    await _reloadSaved();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(tr('Saved as {name}', {'name': slot == 'home' ? tr('Home') : slot == 'work' ? tr('Work') : label})),
      duration: const Duration(seconds: 2),
    ));
  }

  Future<String?> _askName(String initial) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Name this place')),
        content: TextField(controller: c, autofocus: true, decoration: InputDecoration(hintText: tr('Gym, School, Club ...'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel'))),
          TextButton(onPressed: () => Navigator.pop(ctx, c.text.trim().isEmpty ? initial : c.text.trim()), child: Text(tr('Save'))),
        ],
      ),
    );
  }

  /// Star on a result: save it as Home, Work or a favourite.
  Future<void> _saveMenu(Place p) async {
    final slot = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF17202A),
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(p.name, style: const TextStyle(color: Colors.white54))),
          for (final (s, icon, label) in [
            ('home', Icons.home, 'Save as Home'),
            ('work', Icons.work, 'Save as Work'),
            ('fav', Icons.star, 'Add to favourites'),
          ])
            ListTile(
              leading: Icon(icon, color: Colors.white),
              title: Text(tr(label), style: const TextStyle(color: Colors.white)),
              onTap: () => Navigator.pop(ctx, s),
            ),
        ]),
      ),
    );
    if (slot != null) await _saveTo(slot, p);
  }

  /// Long press on a saved place: change or remove it.
  Future<void> _editSaved(SavedPlace s) async {
    final a = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF17202A),
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text('${_label(s)} · ${s.place.name}', style: const TextStyle(color: Colors.white54))),
          ListTile(
            leading: const Icon(Icons.edit_location_alt, color: Colors.white),
            title: Text(tr('Change place'), style: const TextStyle(color: Colors.white)),
            onTap: () => Navigator.pop(ctx, 'change'),
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline, color: Colors.white),
            title: Text(tr('Remove'), style: const TextStyle(color: Colors.white)),
            onTap: () => Navigator.pop(ctx, 'remove'),
          ),
        ]),
      ),
    );
    if (a == 'remove') {
      await widget.saved.remove(s);
      await _reloadSaved();
    } else if (a == 'change') {
      if (s.slot == 'fav') await widget.saved.remove(s);
      _startAssign(s.slot);
    }
  }

  void _changed(String q, {bool submitted = false}) {
    _debounce?.cancel();
    final seq = ++_seq;
    final cat = PlaceSearch.categoryOf(q);
    widget.search.local(q, lon: widget.lon, lat: widget.lat).then((r) {
      if (mounted && seq == _seq) {
        setState(() {
          _local = r;
          _category = cat;
        });
      }
    });
    if (q.trim().length < 3 || cat != null) {
      setState(() {
        _online = const [];
        _loadingOnline = false;
      });
      return;
    }
    _debounce = Timer(Duration(milliseconds: submitted ? 0 : 450), () async {
      setState(() => _loadingOnline = true);
      final r = await widget.search.online(q, lon: widget.lon, lat: widget.lat, submitted: submitted);
      if (!mounted || seq != _seq) return;
      setState(() {
        _loadingOnline = false;
        // do not repeat what the offline list already shows
        _online = [
          for (final p in r)
            if (!_local.any((l) => PlaceSearch.norm(l.name) == PlaceSearch.norm(p.name) && l.metresFrom(p.lon, p.lat) < 200)) p
        ];
      });
    });
  }

  void _pick(Place p) {
    final slot = _assign;
    if (slot != null) {
      setState(() => _assign = null);
      _ctrl.clear();
      _changed('');
      _saveTo(slot, p);
      return;
    }
    widget.search.remember(p);
    Navigator.pop(context, p);
  }

  /// Home / Work button: drive there, or choose it when not set yet.
  void _goSlot(String slot) {
    final s = _slot(slot);
    if (s == null) {
      _startAssign(slot);
    } else {
      Navigator.pop(context, Place(_label(s), s.place.name, s.place.lon, s.place.lat, kind: slot));
    }
  }

  /// Home and Work in the current language; favourites keep the name the driver gave.
  static String _label(SavedPlace s) => s.slot == 'fav' ? s.label : tr(s.label);

  void _searchCategory(Category c) {
    _ctrl.text = tr(c.label);
    _changed(c.words.first);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  static String _dist(double m) => m < 950 ? '${(m / 10).round() * 10} m' : m < 9500 ? '${(m / 1000).toStringAsFixed(1)} km' : '${(m / 1000).round()} km';

  IconData _icon(Place p) => switch (p.kind) {
        'home' => Icons.home,
        'work' => Icons.work,
        'road' => Icons.add_road,
        'pin' => Icons.push_pin_outlined,
        'shopping_mall' || 'department_store' || 'mall' => Icons.local_mall_outlined,
        'hospital' || 'clinic' || 'emergency_or_urgent_care_facility' => Icons.local_hospital_outlined,
        'pharmacy_and_drug_store' || 'pharmacy' => Icons.local_pharmacy_outlined,
        'gas_station' || 'fueling_station' || 'fuel' => Icons.local_gas_station_outlined,
        'restaurant' || 'fast_food_restaurant' || 'casual_eatery' => Icons.restaurant_outlined,
        'cafe' || 'coffee_shop' => Icons.local_cafe_outlined,
        'atm' || 'bank_or_credit_union' || 'bank' => Icons.account_balance_outlined,
        'hotel' || 'lodging' || 'resort' => Icons.hotel_outlined,
        'muslim_place_of_worship' || 'christian_place_of_worship' || 'place_of_worship' => Icons.mosque_outlined,
        'college_university' || 'school' || 'high_school' || 'education' => Icons.school_outlined,
        'train_station' || 'public_transit_facility_or_service' => Icons.train_outlined,
        'park' || 'garden' => Icons.park_outlined,
        'suburb' || 'neighbourhood' || 'district' || 'quarter' => Icons.location_city_outlined,
        'parking' => Icons.local_parking_outlined,
        _ => p.online ? Icons.public : Icons.place_outlined,
      };

  Widget _tile(Place p, {bool recent = false}) {
    final d = p.metresFrom(widget.lon, widget.lat);
    final sub = [if (d < 200000) _dist(d), if (p.detail.isNotEmpty) p.detail, if (p.source.isNotEmpty) p.source].join(' · ');
    return ListTile(
      leading: Icon(recent ? Icons.history : _icon(p), color: Colors.white70),
      title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white)),
      subtitle: sub.isEmpty ? null : Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white54)),
      trailing: _assign != null
          ? null
          : IconButton(icon: const Icon(Icons.star_border, color: Colors.white38), tooltip: 'Save', onPressed: () => _saveMenu(p)),
      onTap: () => _pick(p),
      onLongPress: () => _saveMenu(p),
    );
  }

  Widget _slotButton(String slot, IconData icon, String label) {
    final s = _slot(slot);
    return Expanded(
      child: Material(
        color: const Color(0xFF1B2733),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _goSlot(slot),
          onLongPress: s == null ? null : () => _editSaved(s),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(children: [
              CircleAvatar(radius: 18, backgroundColor: const Color(0xFF2F6FDE), child: Icon(icon, color: Colors.white, size: 20)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr(label), style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                  Text(
                    s == null ? tr('Set ${label.toLowerCase()}') : _dist(s.place.metresFrom(widget.lon, widget.lat)),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _favTile(SavedPlace s) {
    final d = s.place.metresFrom(widget.lon, widget.lat);
    return ListTile(
      leading: const Icon(Icons.star, color: Color(0xFFFFC107)),
      title: Text(s.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white)),
      subtitle: Text([_dist(d), if (s.place.name != s.label) s.place.name].join(' · '),
          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white54)),
      onTap: () => Navigator.pop(context, Place(s.label, s.place.name, s.place.lon, s.place.lat, kind: s.place.kind)),
      onLongPress: () => _editSaved(s),
    );
  }

  @override
  Widget build(BuildContext context) {
    const head = TextStyle(color: Colors.white54, fontSize: 12, letterSpacing: 0.8, fontWeight: FontWeight.w600);
    final empty = _ctrl.text.trim().isEmpty;
    return Scaffold(
      backgroundColor: const Color(0xFF0E141B),
      appBar: AppBar(
        backgroundColor: const Color(0xFF17202A),
        foregroundColor: Colors.white,
        titleSpacing: 0,
        title: TextField(
          controller: _ctrl,
          focusNode: _focus,
          autofocus: true,
          onChanged: _changed,
          onSubmitted: (q) => _changed(q, submitted: true),
          style: const TextStyle(color: Colors.white, fontSize: 18),
          cursorColor: Colors.white,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: switch (_assign) {
              'home' => tr('Search for your home'),
              'work' => tr('Search for your work'),
              'fav' => tr('Search for the place to save'),
              _ => tr('Place, street, category or عربي'),
            },
            hintStyle: const TextStyle(color: Colors.white38),
            border: InputBorder.none,
          ),
        ),
        actions: [
          if (!empty)
            IconButton(
              icon: const Icon(Icons.close),
              onPressed: () {
                _ctrl.clear();
                _changed('');
              },
            ),
        ],
      ),
      body: ListView(children: [
        if (_assign != null) ...[
          Container(
            color: const Color(0xFF243B55),
            padding: const EdgeInsets.fromLTRB(16, 10, 4, 10),
            child: Row(children: [
              Expanded(
                child: Text(
                  tr('Choose ${_assign == 'fav' ? 'a place to save' : 'your ${_assign!}'}: search, or use where you are now.'),
                  style: const TextStyle(color: Colors.white),
                ),
              ),
              TextButton(onPressed: () => setState(() => _assign = null), child: Text(tr('Cancel'))),
            ]),
          ),
          ListTile(
            leading: const Icon(Icons.my_location, color: Colors.white70),
            title: Text(tr('Use where I am now'), style: const TextStyle(color: Colors.white)),
            subtitle: Text('${widget.lat.toStringAsFixed(5)}, ${widget.lon.toStringAsFixed(5)}', style: const TextStyle(color: Colors.white54)),
            onTap: () => _pick(Place(_assign == 'home' ? 'Home' : _assign == 'work' ? 'Work' : tr('Saved place'),
                '${widget.lat.toStringAsFixed(5)}, ${widget.lon.toStringAsFixed(5)}', widget.lon, widget.lat, kind: 'pin')),
          ),
        ],
        if (empty && _assign == null) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: Row(children: [
              _slotButton('home', Icons.home, 'Home'),
              const SizedBox(width: 10),
              _slotButton('work', Icons.work, 'Work'),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final c in categories)
                ActionChip(
                  label: Text(tr(c.label)),
                  onPressed: () => _searchCategory(c),
                  backgroundColor: const Color(0xFF243140),
                  labelStyle: const TextStyle(color: Colors.white),
                  side: BorderSide.none,
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 4, 0),
            child: Row(children: [
              Expanded(child: Text(tr('SAVED'), style: head)),
              TextButton.icon(
                onPressed: () => _startAssign('fav'),
                icon: const Icon(Icons.add, size: 18),
                label: Text(tr('Add')),
              ),
            ]),
          ),
          ..._saved.where((s) => s.slot == 'fav').map(_favTile),
          if (!_saved.any((s) => s.slot == 'fav'))
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text(tr('Tap the star on any result to save it.'), style: const TextStyle(color: Colors.white38, fontSize: 13)),
            ),
          if (_recent.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(16, 14, 16, 4), child: Text(tr('RECENT'), style: head)),
          ..._recent.map((p) => _tile(p, recent: true)),
        ],
        if (!empty && _local.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: Text(_category != null ? tr('NEAREST {cat}', {'cat': Lang.ar ? tr(_category!.label) : _category!.label.toUpperCase()}) : tr('ON THE MAP'), style: head),
          ),
        if (!empty) ..._local.map(_tile),
        if (!empty && (_online.isNotEmpty || _loadingOnline))
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: Row(children: [
              Text(tr('MORE RESULTS ({src})', {'src': PlaceSearch.onlineSource.toUpperCase()}), style: head),
              const SizedBox(width: 8),
              if (_loadingOnline) const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2)),
            ]),
          ),
        if (!empty) ..._online.map(_tile),
        if (_ctrl.text.length >= 2 && _local.isEmpty && _online.isEmpty && !_loadingOnline)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text(tr('Nothing found. Press search on the keyboard to also ask OpenStreetMap.'), style: const TextStyle(color: Colors.white54)),
          ),
      ]),
    );
  }
}
