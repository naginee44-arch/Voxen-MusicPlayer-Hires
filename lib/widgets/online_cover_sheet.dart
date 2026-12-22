import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/track.dart';
import '../providers/music_provider.dart';
import '../services/online_cover_service.dart';
import '../theme/app_theme.dart';

/// Quick action sheet letting the user choose how to change a track's album cover:
/// 1) Search HD covers online
/// 2) Pick a photo from device gallery
/// 3) Reset to original embedded cover (if custom cover is active)
class CoverPickerMenu {
  static void show(BuildContext context, Track track) {
    final music = context.read<MusicProvider>();
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.surfaceDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const Text(
                'เปลี่ยนรูปปกเพลง',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                track.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  color: AppTheme.textSecondary,
                ),
              ),
              const SizedBox(height: 14),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppTheme.accentCyan.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.travel_explore_rounded,
                      color: AppTheme.accentCyan),
                ),
                title: const Text(
                  'ค้นหาปกชัดๆ จากเน็ต (HD 1000×1000)',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'ดึงรูปปกอัลบั้มคมชัดจากอินเทอร์เน็ตมาให้เลือก',
                  style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  OnlineCoverSearchSheet.show(context, track);
                },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: AppTheme.hiResGold.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.photo_library_outlined,
                      color: AppTheme.hiResGold),
                ),
                title: const Text(
                  'เลือกรูปจากในเครื่อง (แกลเลอรี)',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: const Text(
                  'ใช้รูปภาพที่คุณมีอยู่ในมือถือ',
                  style: TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  final changed = await music.changeTrackCover(track);
                  if (changed && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('เปลี่ยนรูปปกเพลงเรียบร้อยแล้ว'),
                      ),
                    );
                  }
                },
              ),
              if (track.customCoverPath != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: Colors.redAccent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.restore_rounded,
                        color: Colors.redAccent),
                  ),
                  title: const Text('คืนค่าปกเดิมจากไฟล์'),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await music.resetTrackCover(track);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('คืนค่าปกเดิมแล้ว')),
                      );
                    }
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class OnlineCoverSearchSheet extends StatefulWidget {
  final Track track;

  const OnlineCoverSearchSheet({super.key, required this.track});

  static void show(BuildContext context, Track track) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surfaceDark,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => OnlineCoverSearchSheet(track: track),
    );
  }

  @override
  State<OnlineCoverSearchSheet> createState() => _OnlineCoverSearchSheetState();
}

class _OnlineCoverSearchSheetState extends State<OnlineCoverSearchSheet> {
  final OnlineCoverService _service = OnlineCoverService();
  late final TextEditingController _searchController;
  List<OnlineCoverCandidate> _results = [];
  bool _isSearching = true;
  bool _isDownloading = false;

  @override
  void initState() {
    super.initState();
    final artist = widget.track.artist == 'Unknown Artist'
        ? ''
        : ' ${widget.track.artist}';
    _searchController = TextEditingController(
      text: '${widget.track.title}$artist'.trim(),
    );
    _runSearch();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _runSearch() async {
    setState(() => _isSearching = true);
    final items = await _service.searchCovers(
      _searchController.text,
      fallbackTitle: widget.track.title,
    );
    if (!mounted) return;
    setState(() {
      _results = items;
      _isSearching = false;
    });
  }

  Future<void> _selectCover(OnlineCoverCandidate item) async {
    setState(() => _isDownloading = true);
    final music = context.read<MusicProvider>();
    final ok = await music.applyOnlineCoverForTrack(widget.track, item.hdUrl);
    if (!mounted) return;
    setState(() => _isDownloading = false);
    if (ok) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('ดาวน์โหลดและเปลี่ยนรูปปก HD เรียบร้อยแล้ว!'),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('ไม่สามารถดาวน์โหลดรูปนี้ได้ ลองเลือกรูปอื่นครับ'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.82,
      minChildSize: 0.5,
      maxChildSize: 0.94,
      expand: false,
      builder: (context, scrollController) {
        return Stack(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const Text(
                    'ค้นหารูปปกชัดๆ จากเน็ต (HD)',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _searchController,
                          textInputAction: TextInputAction.search,
                          onSubmitted: (_) => _runSearch(),
                          decoration: InputDecoration(
                            hintText: 'ชื่อเพลง หรือ ศิลปิน...',
                            prefixIcon: const Icon(Icons.search_rounded),
                            filled: true,
                            fillColor: AppTheme.surfaceElevated,
                            contentPadding:
                                const EdgeInsets.symmetric(vertical: 0),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: _isSearching ? null : _runSearch,
                        child: const Text('ค้นหา'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Expanded(
                    child: _isSearching
                        ? const Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                CircularProgressIndicator(),
                                SizedBox(height: 12),
                                Text('กำลังค้นหารูปปก HD จากเน็ต...'),
                              ],
                            ),
                          )
                        : _results.isEmpty
                            ? const Center(
                                child: Text(
                                  'ไม่พบรูปปก ลองปรับคำค้นหาด้านบนดูครับ',
                                  style:
                                      TextStyle(color: AppTheme.textSecondary),
                                ),
                              )
                            : GridView.builder(
                                controller: scrollController,
                                physics: const BouncingScrollPhysics(),
                                gridDelegate:
                                    const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 2,
                                  crossAxisSpacing: 12,
                                  mainAxisSpacing: 12,
                                  childAspectRatio: 0.85,
                                ),
                                itemCount: _results.length,
                                itemBuilder: (_, i) {
                                  final item = _results[i];
                                  return GestureDetector(
                                    onTap: () => _selectCover(item),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(14),
                                      child: Stack(
                                        fit: StackFit.expand,
                                        children: [
                                          Image.network(
                                            item.thumbUrl,
                                            fit: BoxFit.cover,
                                            errorBuilder: (_, _, _) =>
                                                Container(
                                              color: AppTheme.surfaceElevated,
                                              child: const Icon(
                                                  Icons.broken_image_outlined),
                                            ),
                                          ),
                                          Positioned(
                                            top: 6,
                                            right: 6,
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 2),
                                              decoration: BoxDecoration(
                                                color: Colors.black
                                                    .withValues(alpha: 0.7),
                                                borderRadius:
                                                    BorderRadius.circular(6),
                                              ),
                                                child: Text(
                                                  item.source,
                                                  style: const TextStyle(
                                                    color: AppTheme.hiResGold,
                                                    fontSize: 9.5,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                            ),
                                          ),
                                          Positioned(
                                            left: 0,
                                            right: 0,
                                            bottom: 0,
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.fromLTRB(
                                                      8, 18, 8, 8),
                                              decoration: BoxDecoration(
                                                gradient: LinearGradient(
                                                  begin: Alignment.topCenter,
                                                  end: Alignment.bottomCenter,
                                                  colors: [
                                                    Colors.transparent,
                                                    Colors.black.withValues(
                                                        alpha: 0.85),
                                                  ],
                                                ),
                                              ),
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Text(
                                                    item.album.isNotEmpty
                                                        ? item.album
                                                        : item.title,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: Colors.white,
                                                    ),
                                                  ),
                                                  Text(
                                                    item.artist,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 10.5,
                                                      color: Colors.white
                                                          .withValues(
                                                              alpha: 0.78),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                  ),
                ],
              ),
            ),
            if (_isDownloading)
              Container(
                color: Colors.black.withValues(alpha: 0.65),
                child: const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 12),
                      Text('กำลังดาวน์โหลดและบันทึกรูปปก HD...'),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

