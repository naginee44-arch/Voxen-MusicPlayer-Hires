import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../providers/music_provider.dart';
import '../services/online_tag_service.dart';
import '../theme/app_theme.dart';

class TagEditorSheet extends StatefulWidget {
  final Track track;

  const TagEditorSheet({super.key, required this.track});

  static Future<void> show(BuildContext context, Track track) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surfaceDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => TagEditorSheet(track: track),
    );
  }

  @override
  State<TagEditorSheet> createState() => _TagEditorSheetState();
}

class _TagEditorSheetState extends State<TagEditorSheet> {
  final OnlineTagService _tagService = OnlineTagService();

  late final TextEditingController _searchCtrl;
  late final TextEditingController _titleCtrl;
  late final TextEditingController _artistCtrl;
  late final TextEditingController _albumCtrl;
  late final TextEditingController _yearCtrl;
  late final TextEditingController _trackNumCtrl;
  late final TextEditingController _genreCtrl;
  late final TextEditingController _lyricsCtrl;

  List<OfficialTagCandidate> _candidates = [];
  bool _isSearching = false;
  bool _hasSearched = false;
  bool _isSaving = false;
  String? _selectedCoverUrl;
  bool _applySelectedCover = true;

  @override
  void initState() {
    super.initState();
    final t = widget.track;
    final defaultQuery = t.artist == 'Unknown Artist'
        ? t.title
        : '${t.title} ${t.artist}';
    _searchCtrl = TextEditingController(text: defaultQuery);
    _titleCtrl = TextEditingController(text: t.title);
    _artistCtrl = TextEditingController(text: t.artist);
    _albumCtrl = TextEditingController(text: t.album);
    _yearCtrl = TextEditingController(text: t.year?.toString() ?? '');
    _trackNumCtrl = TextEditingController(text: t.trackNumber?.toString() ?? '');
    _genreCtrl = TextEditingController(text: t.genre ?? '');
    _lyricsCtrl = TextEditingController(text: t.embeddedLyrics ?? '');
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _titleCtrl.dispose();
    _artistCtrl.dispose();
    _albumCtrl.dispose();
    _yearCtrl.dispose();
    _trackNumCtrl.dispose();
    _genreCtrl.dispose();
    _lyricsCtrl.dispose();
    super.dispose();
  }

  Future<void> _searchOfficialTags() async {
    final q = _searchCtrl.text.trim();
    if (q.isEmpty) return;
    setState(() {
      _isSearching = true;
      _hasSearched = true;
    });
    final list = await _tagService.searchOfficialTags(q);
    if (!mounted) return;
    setState(() {
      _candidates = list;
      _isSearching = false;
    });
  }

  void _applyCandidate(OfficialTagCandidate c) {
    setState(() {
      _titleCtrl.text = c.title;
      _artistCtrl.text = c.artist;
      _albumCtrl.text = c.album;
      if (c.year != null) _yearCtrl.text = c.year.toString();
      if (c.trackNumber != null) _trackNumCtrl.text = c.trackNumber.toString();
      if (c.genre != null && c.genre!.isNotEmpty) _genreCtrl.text = c.genre!;
      if (c.hdCoverUrl != null && c.hdCoverUrl!.isNotEmpty) {
        _selectedCoverUrl = c.hdCoverUrl;
        _applySelectedCover = true;
      }
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('เติม Tag จาก ${c.source} แล้ว — กด "บันทึกลงไฟล์เพลง" เพื่อยืนยัน'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _importLyricsFile(MusicProvider music) async {
    final res = await music.importLyricsFileForTrack(widget.track);
    if (!mounted) return;
    if (res.ok && res.lyricsText != null) {
      setState(() {
        _lyricsCtrl.text = res.lyricsText!;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res.writtenToFile
                ? 'นำเข้าและฝังเนื้อเพลงลงไฟล์เพลงเรียบร้อยแล้ว!'
                : 'นำเข้าเนื้อเพลงเรียบร้อยแล้ว (กดบันทึกเพื่ออัปเดต Tag)',
          ),
        ),
      );
    }
  }

  Future<void> _saveToAudioFile(MusicProvider music) async {
    setState(() => _isSaving = true);
    final res = await music.updateTrackMetadata(
      track: widget.track,
      title: _titleCtrl.text,
      artist: _artistCtrl.text,
      album: _albumCtrl.text,
      year: int.tryParse(_yearCtrl.text.trim()),
      trackNumber: int.tryParse(_trackNumCtrl.text.trim()),
      genre: _genreCtrl.text.trim(),
      lyrics: _lyricsCtrl.text.trim().isEmpty ? null : _lyricsCtrl.text.trim(),
      officialCoverUrl: _applySelectedCover ? _selectedCoverUrl : null,
    );
    if (!mounted) return;
    setState(() => _isSaving = false);
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          res.writtenToFile
              ? 'บันทึก Tag ลงไฟล์เพลงจริงเรียบร้อยแล้ว!'
              : 'อัปเดตในแอปแล้ว (กรุณาอนุญาต "สิทธิ์เข้าถึงไฟล์ทั้งหมด" เพื่อเขียนลงไฟล์เพลงจริง)',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final music = context.read<MusicProvider>();
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return DraggableScrollableSheet(
      initialChildSize: 0.88,
      minChildSize: 0.55,
      maxChildSize: 0.96,
      expand: false,
      builder: (context, scrollController) {
        return Padding(
          padding: EdgeInsets.only(bottom: bottomInset),
          child: Column(
            children: [
              // Drag handle + Title bar
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
                child: Column(
                  children: [
                    Container(
                      width: 40,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    Row(
                      children: [
                        const Icon(Icons.edit_note_rounded,
                            color: AppTheme.accentCyan, size: 24),
                        const SizedBox(width: 8),
                        const Expanded(
                          child: Text(
                            'แก้ไข Tag เพลง (บันทึกลงไฟล์จริง)',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        FilledButton.icon(
                          onPressed: _isSaving
                              ? null
                              : () => _saveToAudioFile(music),
                          icon: _isSaving
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2, color: Colors.black),
                                )
                              : const Icon(Icons.save_rounded, size: 17),
                          label: const Text('บันทึก'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(18, 14, 18, 28),
                  children: [
                    // Official Multi-Source Web Tag Lookup Card
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppTheme.accentCyan.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: AppTheme.accentCyan.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.verified_rounded,
                                  size: 18, color: AppTheme.accentCyan),
                              SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  'ค้นหา Tag จากเว็บทางการ (Apple Music / Deezer / MusicBrainz)',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: AppTheme.accentCyan,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _searchCtrl,
                                  textInputAction: TextInputAction.search,
                                  onSubmitted: (_) => _searchOfficialTags(),
                                  decoration: InputDecoration(
                                    hintText: 'พิมพ์ชื่อเพลง / ศิลปิน...',
                                    isDense: true,
                                    filled: true,
                                    fillColor: AppTheme.surfaceElevated,
                                    border: OutlineInputBorder(
                                      borderRadius: BorderRadius.circular(12),
                                      borderSide: BorderSide.none,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.icon(
                                onPressed:
                                    _isSearching ? null : _searchOfficialTags,
                                icon: _isSearching
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: Colors.black),
                                      )
                                    : const Icon(Icons.search_rounded, size: 18),
                                label: const Text('ค้นหา'),
                              ),
                            ],
                          ),
                          if (_hasSearched && !_isSearching) ...[
                            const SizedBox(height: 12),
                            if (_candidates.isEmpty)
                              const Text(
                                'ไม่พบ Tag ทางการจากคำค้นนี้ ลองเปลี่ยนชื่อเพลงหรือศิลปินดูครับ',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppTheme.textSecondary,
                                ),
                              )
                            else ...[
                              Text(
                                'พบ ${_candidates.length} แบบจากเว็บทางการ (แตะเพื่อเลือกใช้):',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: AppTheme.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 8),
                              SizedBox(
                                height: 220,
                                child: ListView.separated(
                                  itemCount: _candidates.length,
                                  separatorBuilder: (_, _) =>
                                      const SizedBox(height: 6),
                                  itemBuilder: (_, idx) {
                                    final c = _candidates[idx];
                                    return InkWell(
                                      borderRadius: BorderRadius.circular(12),
                                      onTap: () => _applyCandidate(c),
                                      child: Container(
                                        padding: const EdgeInsets.all(8),
                                        decoration: BoxDecoration(
                                          color: AppTheme.surfaceElevated,
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          border: Border.all(
                                            color: Colors.white
                                                .withValues(alpha: 0.08),
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            ClipRRect(
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              child: c.thumbnailUrl != null
                                                  ? Image.network(
                                                      c.thumbnailUrl!,
                                                      width: 46,
                                                      height: 46,
                                                      fit: BoxFit.cover,
                                                      errorBuilder: (_, _, _) =>
                                                          _placeholderThumb(),
                                                    )
                                                  : _placeholderThumb(),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Row(
                                                    children: [
                                                      Container(
                                                        padding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                                horizontal: 6,
                                                                vertical: 1.5),
                                                        decoration:
                                                            BoxDecoration(
                                                          color: AppTheme
                                                              .accentCyan
                                                              .withValues(
                                                                  alpha: 0.16),
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(6),
                                                        ),
                                                        child: Text(
                                                          c.source,
                                                          style:
                                                              const TextStyle(
                                                            fontSize: 9.5,
                                                            fontWeight:
                                                                FontWeight.w700,
                                                            color: AppTheme
                                                                .accentCyan,
                                                          ),
                                                        ),
                                                      ),
                                                      if (c.year != null) ...[
                                                        const SizedBox(
                                                            width: 6),
                                                        Text(
                                                          '${c.year}',
                                                          style:
                                                              const TextStyle(
                                                            fontSize: 10.5,
                                                            color: AppTheme
                                                                .textSecondary,
                                                          ),
                                                        ),
                                                      ],
                                                      if (c.genre != null &&
                                                          c.genre!
                                                              .isNotEmpty) ...[
                                                        const SizedBox(
                                                            width: 6),
                                                        Flexible(
                                                          child: Text(
                                                            c.genre!,
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style:
                                                                const TextStyle(
                                                              fontSize: 10.5,
                                                              color: AppTheme
                                                                  .hiResGold,
                                                            ),
                                                          ),
                                                        ),
                                                      ],
                                                    ],
                                                  ),
                                                  const SizedBox(height: 3),
                                                  Text(
                                                    c.title,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      fontSize: 13,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                  Text(
                                                    '${c.artist} • ${c.album}',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      fontSize: 11.5,
                                                      color: AppTheme
                                                          .textSecondary,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const Icon(
                                              Icons.add_circle_outline_rounded,
                                              color: AppTheme.accentCyan,
                                              size: 20,
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                          ],
                          if (_selectedCoverUrl != null) ...[
                            const SizedBox(height: 8),
                            CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              value: _applySelectedCover,
                              activeColor: AppTheme.accentCyan,
                              title: const Text(
                                'ฝังรูปปก HD ทางการลงในไฟล์เพลงนี้ด้วย',
                                style: TextStyle(fontSize: 12.5),
                              ),
                              onChanged: (v) => setState(
                                  () => _applySelectedCover = v ?? true),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Manual Tag Fields
                    _field('ชื่อเพลง (Title)', _titleCtrl),
                    const SizedBox(height: 10),
                    _field('ศิลปิน (Artist)', _artistCtrl),
                    const SizedBox(height: 10),
                    _field('อัลบั้ม (Album)', _albumCtrl),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _field('ปี (Year)', _yearCtrl,
                              keyboardType: TextInputType.number),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _field('ลำดับเพลง (#)', _trackNumCtrl,
                              keyboardType: TextInputType.number),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    _field('แนวเพลง (Genre)', _genreCtrl),
                    const SizedBox(height: 14),

                    // Lyrics Section + Import .lrc/.txt directly into audio file
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'เนื้อเพลง (ฝังลงไฟล์เพลง)',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.textPrimary,
                            ),
                          ),
                        ),
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            visualDensity: VisualDensity.compact,
                          ),
                          onPressed: () => _importLyricsFile(music),
                          icon: const Icon(Icons.file_upload_outlined, size: 16),
                          label: const Text('นำเข้า .lrc / .txt',
                              style: TextStyle(fontSize: 12)),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: _lyricsCtrl,
                      maxLines: 6,
                      minLines: 4,
                      style: const TextStyle(fontSize: 12.5, height: 1.4),
                      decoration: InputDecoration(
                        hintText: 'วางเนื้อเพลง หรือกด "นำเข้า .lrc / .txt" ด้านบน...',
                        filled: true,
                        fillColor: AppTheme.surfaceElevated,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _placeholderThumb() {
    return Container(
      width: 46,
      height: 46,
      color: Colors.white.withValues(alpha: 0.08),
      child: const Icon(Icons.music_note_rounded,
          size: 20, color: AppTheme.textSecondary),
    );
  }

  Widget _field(
    String label,
    TextEditingController ctrl, {
    TextInputType? keyboardType,
  }) {
    return TextField(
      controller: ctrl,
      keyboardType: keyboardType,
      decoration: InputDecoration(
        labelText: label,
        filled: true,
        fillColor: AppTheme.surfaceElevated,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide.none,
        ),
      ),
    );
  }
}

