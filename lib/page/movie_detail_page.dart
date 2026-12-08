import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:youtube_player_iframe/youtube_player_iframe.dart';
import '../components/add_comment_bottom_sheet.dart';
import '../components/comment_item_tile.dart';
import '../core/app_colors.dart';
import '../core/banana_score_helper.dart';
import '../data/models/comment_model.dart';
import '../data/models/movie_detail_model.dart';
import '../data/models/movie_model.dart';
import '../data/services/comment_service.dart';
import '../data/services/tmdb_service.dart';
import '../data/services/translation_service.dart';
import '../data/services/watchlist_service.dart';
import 'explore_filter_page.dart';

class MovieDetailPage extends StatefulWidget {
  final MovieModel movie;
  // [TRAILER - PARAMETER AUTOPLAY]
  // Bernilai true jika halaman dibuka dari tombol "Tonton Trailer" di Beranda,
  // sehingga pemutar YouTube langsung aktif tanpa perlu klik tombol play lagi.
  final bool autoPlayTrailer;

  const MovieDetailPage({
    super.key,
    required this.movie,
    this.autoPlayTrailer = false,
  });

  @override
  State<MovieDetailPage> createState() => _MovieDetailPageState();
}

class _MovieDetailPageState extends State<MovieDetailPage> {
  final TmdbService _tmdbService = TmdbService();
  final WatchlistService _watchlistService = WatchlistService();
  final TranslationService _translationService = TranslationService();
  final CommentService _commentService = CommentService();

  MovieDetailModel? _detail;
  bool _isLoading = true;
  bool _isInWatchlist = false;

  String _displayOverview = '';
  bool _isTranslating = false;
  bool _isTranslatedByAI = false;
  bool _isRateLimitedFallback = false;
  String? _translationError;

  // [TRAILER - STATE PEMUTAR YOUTUBE]
  // _youtubeController : Pengontrol iframe player YouTube (play, pause, ganti video).
  // _isPlayingTrailer  : Menentukan apakah header menampilkan video player atau gambar backdrop.
  // _activeVideoKey    : Menyimpan ID/key video YouTube yang sedang dipilih/diputar.
  YoutubePlayerController? _youtubeController;
  bool _isPlayingTrailer = false;
  String? _activeVideoKey;

  @override
  void initState() {
    super.initState();
    _displayOverview = widget.movie.overview;
    _loadDetailAndWatchlistStatus();
  }

  @override
  void dispose() {
    _youtubeController?.close(); // Tutup controller YouTube saat keluar halaman untuk cegah memory leak
    super.dispose();
  }

  Future<void> _loadDetailAndWatchlistStatus() async {
    setState(() => _isLoading = true);

    final isSaved = await _watchlistService.isMovieInWatchlist(widget.movie.id);
    final detail = await _tmdbService.getMovieDetail(widget.movie.id);

    if (!mounted) return;

    final initialOverview = detail?.overview.isNotEmpty == true
        ? detail!.overview
        : widget.movie.overview;

    setState(() {
      _isInWatchlist = isSaved;
      _detail = detail;
      _displayOverview = initialOverview;
      _isLoading = false;

      // [TRAILER - INISIALISASI OTOMATIS SAAT DETAIL SELESAI DIMUAT]
      // Ambil trailer utama dari hasil API. Jika halaman dibuka dengan autoPlayTrailer == true,
      // langsung aktifkan mode pemutar YouTube (_isPlayingTrailer = true).
      final mainTrailer = detail?.mainTrailer; // Ambil 1 trailer utama terbaik dari model
      if (mainTrailer != null) { // Pastikan film memiliki trailer YouTube yang valid
        _activeVideoKey = mainTrailer.key; // Simpan key video YouTube ke state aktif
        _initYoutubeController(mainTrailer.key); // Siapkan controller YouTube player dengan key tersebut
        if (widget.autoPlayTrailer) { // Cek apakah user datang dari tombol "Tonton Trailer" di Beranda
          _isPlayingTrailer = true; // Jika ya, langsung tampilkan player YouTube tanpa perlu klik lagi
        }
      }
    });

    // Jika sinopsis berasal dari bahasa Inggris fallback, terjemahkan via Gemini
    if (detail != null && detail.isFromEnglishFallback && detail.overview.trim().isNotEmpty) {
      _translateSynopsis(detail.id, detail.overview);
    }
  }

  Future<void> _translateSynopsis(int movieId, String englishText) async {
    setState(() {
      _isTranslating = true;
      _isRateLimitedFallback = false;
      _translationError = null;
    });

    final result = await _translationService.translateMovieOverview(
      movieId: movieId,
      englishText: englishText,
    );

    if (!mounted) return;

    setState(() {
      _isTranslating = false;
      _displayOverview = result.text;
      _isTranslatedByAI = result.isTranslated;
      _isRateLimitedFallback = result.isRateLimited;
      _translationError = result.status == TranslationStatus.error ? result.errorMessage : null;
    });
  }

  // [TRAILER - MEMBUAT CONTROLLER YOUTUBE PLAYER]
  // Menggunakan package youtube_player_iframe dengan parameter kontrol & layar penuh aktif.
  void _initYoutubeController(String videoKey) {
    _youtubeController = YoutubePlayerController.fromVideoId( // Inisialisasi player langsung menggunakan ID video YouTube
      videoId: videoKey, // Kode unik video YouTube (misal: "8ugaeA-nMTc")
      autoPlay: true, // Video langsung berjalan otomatis saat player dimuat
      params: const YoutubePlayerParams(
        showFullscreenButton: true, // Tampilkan tombol layar penuh
        showControls: true, // Tampilkan kontrol play/pause dan timeline video
        mute: false, // Suara video aktif secara default
      ),
    );
  }

  // [TRAILER - MEMUTAR / MENGGANTI KLIP VIDEO]
  // Dipanggil saat tombol "Putar Trailer Resmi" atau kartu di "Video & Klip Tambahan" diketuk.
  void _playVideo(String videoKey) {
    setState(() { // Perbarui tampilan UI
      _activeVideoKey = videoKey; // Tandai video mana yang sedang aktif dipilih
      _isPlayingTrailer = true; // Ubah header dari gambar backdrop menjadi pemutar YouTube
    });

    if (_youtubeController == null) { // Jika controller belum dibuat sebelumnya
      _initYoutubeController(videoKey); // Buat controller baru
    } else {
      _youtubeController!.loadVideoById(videoId: videoKey); // Jika sudah ada, langsung ganti ke video baru tanpa bikin ulang player
    }
  }

  Future<void> _toggleWatchlist() async {
    try {
      final isNowSaved = await _watchlistService.toggleWatchlist(widget.movie);
      if (!mounted) return;

      setState(() {
        _isInWatchlist = isNowSaved;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: isNowSaved ? AppColors.statusFresh : AppColors.surfaceCard,
          content: Text(
            isNowSaved
                ? 'Film "${widget.movie.title}" disimpan ke Watchlist! 🔖'
                : 'Film dihapus dari Watchlist.',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.statusRotten,
          content: Text(e.toString().replaceAll('Exception: ', '')),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final score = BananaScoreHelper.calculate(_detail?.voteAverage ?? widget.movie.voteAverage);
    final backdropUrl = _detail?.backdropUrl.isNotEmpty == true
        ? _detail!.backdropUrl
        : widget.movie.backdropUrl;

    return Scaffold(
      backgroundColor: AppColors.backgroundPrimary,
      body: _isLoading
          ? const Center(
              child: CircularProgressIndicator(color: AppColors.accentYellow),
            )
          : CustomScrollView(
        slivers: [
          // 1. Interactive Header (Backdrop / YouTube Player)
          SliverAppBar(
            expandedHeight: 250,
            pinned: true,
            backgroundColor: AppColors.backgroundPrimary,
            leading: IconButton(
              icon: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.6),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 18),
              ),
              onPressed: () => Navigator.pop(context),
            ),
            actions: [
              IconButton(
                icon: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.6),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    _isInWatchlist ? Icons.bookmark_added_rounded : Icons.bookmark_add_outlined,
                    color: _isInWatchlist ? AppColors.accentYellow : Colors.white,
                    size: 20,
                  ),
                ),
                tooltip: _isInWatchlist ? 'Hapus dari Watchlist' : 'Simpan ke Watchlist',
                onPressed: _toggleWatchlist,
              ),
              const SizedBox(width: 8),
            ],
            flexibleSpace: FlexibleSpaceBar(
              // [TRAILER - SWITCH TAMPILAN HEADER]
              // Jika _isPlayingTrailer aktif, tampilkan pemutar YouTube; jika belum, tampilkan gambar backdrop + tombol Play.
              background: _isPlayingTrailer && _youtubeController != null // Cek apakah mode putar aktif & controller siap
                  ? YoutubePlayer( // Render widget pemutar YouTube di area header
                      controller: _youtubeController!, // Hubungkan dengan controller video aktif
                      aspectRatio: 16 / 9, // Gunakan rasio standar video layar lebar 16:9
                    )
                  : Stack(
                      fit: StackFit.expand,
                      children: [
                        // Backdrop Image
                        if (backdropUrl.isNotEmpty)
                          CachedNetworkImage(
                            imageUrl: backdropUrl,
                            fit: BoxFit.cover,
                            placeholder: (_, __) => Container(color: AppColors.surfaceElevated),
                            errorWidget: (_, __, ___) => Container(color: AppColors.surfaceCard),
                          )
                        else
                          Container(color: AppColors.surfaceElevated),

                        // Gradient Fade
                        Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.black.withValues(alpha: 0.4),
                                Colors.transparent,
                                AppColors.backgroundPrimary.withValues(alpha: 0.7),
                                AppColors.backgroundPrimary,
                              ],
                              stops: const [0.0, 0.3, 0.8, 1.0],
                            ),
                          ),
                        ),

                        // Play Trailer Button Overlay
                        Center(
                          child: _activeVideoKey != null // Cek apakah film ini punya key video YouTube
                              ? GestureDetector(
                                  onTap: () => _playVideo(_activeVideoKey!), // Jika tombol diketuk, mulai putar trailer utama
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(alpha: 0.75),
                                      borderRadius: BorderRadius.circular(30),
                                      border: Border.all(color: AppColors.accentYellow, width: 1.5),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(Icons.play_arrow_rounded, color: AppColors.accentYellow, size: 28),
                                        SizedBox(width: 8),
                                        Text(
                                          'Putar Trailer Resmi',
                                          style: TextStyle(
                                            color: Colors.white,
                                            fontSize: 14,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              : Container( // Fallback UI jika film tidak memiliki trailer (mencegah player kosong/crash)
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: 0.65),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: const Text(
                                    'Trailer Tidak Tersedia', // Pesan status aman saat trailer kosong
                                    style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
                                  ),
                                ),
                        ),
                      ],
                    ),
            ),
          ),

          // 2. Movie Content Body
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Title
                  Text(
                    _detail?.title ?? widget.movie.title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                    ),
                  ),

                  // Tagline
                  if (_detail?.tagline.isNotEmpty == true) ...[
                    const SizedBox(height: 4),
                    Text(
                      '"${_detail!.tagline}"',
                      style: const TextStyle(
                        color: AppColors.accentYellow,
                        fontStyle: FontStyle.italic,
                        fontSize: 13,
                      ),
                    ),
                  ],

                  const SizedBox(height: 14),

                  // Metadata Row (Release Year, Duration, Rating)
                  Row(
                    children: [
                      // Release Year
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceElevated,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          _detail?.releaseYear ?? widget.movie.releaseYear,
                          style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(width: 8),

                      // Duration
                      if (_detail != null && _detail!.runtime > 0) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceElevated,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            _detail!.formattedDuration,
                            style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],

                      // Banana Meter Score Box
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.8),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: score.color.withValues(alpha: 0.6), width: 1),
                        ),
                        child: Row(
                          children: [
                            Text(score.icon, style: const TextStyle(fontSize: 13)),
                            const SizedBox(width: 5),
                            Text(
                              '${score.percentage}% ${score.label}',
                              style: TextStyle(
                                color: score.color,
                                fontSize: 12,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),

                  const SizedBox(height: 16),

                  // Genre Chips
                  if (_detail?.genres.isNotEmpty == true) ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: _detail!.genres.map((g) {
                        return GestureDetector(
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => ExploreFilterPage(initialGenreId: g.id),
                              ),
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceCard,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: AppColors.inputBorder),
                            ),
                            child: Text(
                              g.name,
                              style: const TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 20),
                  ],

                  // Sinopsis & Status Terjemahan
                  Row(
                    children: [
                      const Text(
                        'Sinopsis',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (_isTranslating) ...[
                        const SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.accentYellow,
                          ),
                        ),
                        const SizedBox(width: 6),
                        const Text(
                          'Menerjemahkan...',
                          style: TextStyle(
                            color: AppColors.accentYellow,
                            fontSize: 11,
                            fontStyle: FontStyle.italic,
                          ),
                        ),
                      ] else if (_isTranslatedByAI) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppColors.accentYellow.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: AppColors.accentYellow.withValues(alpha: 0.4),
                              width: 0.8,
                            ),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.translate_rounded,
                                size: 11,
                                color: AppColors.accentYellow,
                              ),
                              SizedBox(width: 4),
                              Text(
                                'Terjemahan Indonesia',
                                style: TextStyle(
                                  color: AppColors.accentYellow,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ] else if (_isRateLimitedFallback) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceElevated,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'Teks Asli (EN)',
                            style: TextStyle(
                              color: AppColors.textSecondary,
                              fontSize: 10,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        GestureDetector(
                          onTap: () {
                            if (_detail != null) {
                              _translationService.resetCooldown();
                              _translateSynopsis(_detail!.id, _detail!.overview);
                            }
                          },
                          child: const Icon(
                            Icons.refresh_rounded,
                            size: 14,
                            color: AppColors.accentYellow,
                          ),
                        ),
                      ] else if (_translationError != null) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: Colors.red.withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: Colors.red.withValues(alpha: 0.4),
                              width: 0.8,
                            ),
                          ),
                          child: const Text(
                            'Teks Asli (Tap Terjemahkan)',
                            style: TextStyle(
                              color: Colors.redAccent,
                              fontSize: 10,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        GestureDetector(
                          onTap: () {
                            if (_detail != null) {
                              _translateSynopsis(_detail!.id, _detail!.overview);
                            }
                          },
                          child: const Icon(
                            Icons.refresh_rounded,
                            size: 14,
                            color: AppColors.accentYellow,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _displayOverview.isNotEmpty
                        ? _displayOverview
                        : 'Belum ada sinopsis untuk film ini.',
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 14,
                      height: 1.5,
                    ),
                  ),

                  const SizedBox(height: 24),

                  // [TRAILER - DAFTAR VIDEO & KLIP TAMBAHAN]
                  // Menampilkan semua video YouTube terkait film (Trailer lain, Teaser, Behind the Scenes) secara horizontal.
                  // Jika salah satu kartu diketuk, player di header otomatis berganti ke video tersebut.
                  if (_detail != null && _detail!.videos.isNotEmpty) ...[ // Tampilkan seksi ini hanya jika film punya daftar video
                    const Text(
                      '🎬 Video & Klip Tambahan',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 110,
                      child: ListView.separated( // Daftar klip video yang bisa digeser horizontal
                        scrollDirection: Axis.horizontal,
                        itemCount: _detail!.videos.length, // Jumlah total video/klip milik film
                        separatorBuilder: (_, __) => const SizedBox(width: 12),
                        itemBuilder: (context, index) {
                          final video = _detail!.videos[index]; // Ambil objek video pada urutan ke-index
                          final isSelected = _activeVideoKey == video.key; // Tandai kartu kuning jika video ini sedang diputar

                          return GestureDetector(
                            onTap: () => _playVideo(video.key), // Ganti video di player utama saat kartu klip ini diketuk
                            child: Container(
                              width: 170,
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: isSelected ? AppColors.surfaceElevated : AppColors.surfaceCard,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isSelected ? AppColors.accentYellow : AppColors.inputBorder,
                                  width: isSelected ? 1.5 : 0.8,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.play_circle_fill_rounded,
                                        color: isSelected ? AppColors.accentYellow : Colors.white,
                                        size: 20,
                                      ),
                                      const SizedBox(width: 6),
                                      Expanded(
                                        child: Text(
                                          video.type,
                                          style: TextStyle(
                                            color: isSelected ? AppColors.accentYellow : Colors.white,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w800,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                  Text(
                                    video.name,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: AppColors.textSecondary,
                                      fontSize: 11,
                                    ),
                                  ),
                                  Text(
                                    video.site,
                                    style: const TextStyle(
                                      color: AppColors.textMuted,
                                      fontSize: 10,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],

                  // Pemeran Utama (Cast)
                  if (_detail != null && _detail!.cast.isNotEmpty) ...[
                    const Text(
                      '👥 Pemeran Utama',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 155,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: _detail!.cast.take(15).length,
                        separatorBuilder: (_, __) => const SizedBox(width: 12),
                        itemBuilder: (context, index) {
                          final actor = _detail!.cast[index];

                          return SizedBox(
                            width: 85,
                            child: Column(
                              children: [
                                // Foto Aktor
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(42),
                                  child: Container(
                                    width: 76,
                                    height: 76,
                                    color: AppColors.surfaceElevated,
                                    child: actor.profileUrl.isNotEmpty
                                        ? CachedNetworkImage(
                                            imageUrl: actor.profileUrl,
                                            fit: BoxFit.cover,
                                            placeholder: (_, __) => Container(color: AppColors.surfaceElevated),
                                            errorWidget: (_, __, ___) => const Icon(
                                              Icons.person_rounded,
                                              color: AppColors.textSecondary,
                                              size: 36,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.person_rounded,
                                            color: AppColors.textSecondary,
                                            size: 36,
                                          ),
                                  ),
                                ),
                                const SizedBox(height: 8),

                                // Nama Aktor
                                Text(
                                  actor.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),

                                // Karakter
                                Text(
                                  actor.character,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                    color: AppColors.textSecondary,
                                    fontSize: 10,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],

                  // 💬 Ulasan & Diskusi Komunitas (Comments Section)
                  _buildCommentsSection(),

                  const SizedBox(height: 24),

                  // Tombol Simpan Watchlist Besar di Bawah
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton.icon(
                      onPressed: _toggleWatchlist,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _isInWatchlist ? AppColors.surfaceElevated : AppColors.accentYellow,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(
                            color: _isInWatchlist ? AppColors.accentYellow : Colors.transparent,
                            width: 1,
                          ),
                        ),
                      ),
                      icon: Icon(
                        _isInWatchlist ? Icons.bookmark_added_rounded : Icons.bookmark_add_outlined,
                        color: _isInWatchlist ? AppColors.accentYellow : Colors.black,
                      ),
                      label: Text(
                        _isInWatchlist ? 'Tersimpan di Watchlist' : 'Simpan ke Watchlist',
                        style: TextStyle(
                          color: _isInWatchlist ? AppColors.accentYellow : Colors.black,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),

                  const SizedBox(height: 32),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // --- Ulasan Komunitas (Comments Section) ---
  Widget _buildCommentsSection() {
    final currentUserId = _commentService.currentUserId;

    return StreamBuilder<List<CommentModel>>(
      stream: _commentService.getCommentsStream(widget.movie.id),
      builder: (context, snapshot) {
        final comments = snapshot.data ?? [];
        final commentCount = comments.length;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header Section: Title, Counter & "Tulis Ulasan" button
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Text(
                      '💬 Ulasan Komunitas',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (snapshot.hasData) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.surfaceElevated,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '$commentCount',
                          style: const TextStyle(
                            color: AppColors.accentYellow,
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.accentYellow,
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.rate_review_outlined, size: 16),
                  label: const Text(
                    'Tulis Ulasan',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 12.5,
                    ),
                  ),
                  onPressed: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    final added = await AddCommentBottomSheet.show(
                      context,
                      movieId: widget.movie.id,
                      movieTitle: _detail?.title ?? widget.movie.title,
                    );
                    if (added == true && mounted) {
                      messenger.showSnackBar(
                        const SnackBar(
                          backgroundColor: AppColors.statusFresh,
                          content: Text('Ulasan Anda berhasil dipublikasikan! 🍌'),
                          duration: Duration(seconds: 2),
                        ),
                      );
                    }
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Content: Loading / Empty State / List of comments
            if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData)
              const Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(AppColors.accentYellow),
                  ),
                ),
              )
            else if (comments.isEmpty)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppColors.surfaceCard,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.inputBorder, width: 0.8),
                ),
                child: Column(
                  children: [
                    const Text('🍌', style: TextStyle(fontSize: 28)),
                    const SizedBox(height: 8),
                    const Text(
                      'Belum ada ulasan untuk film ini',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Jadilah yang pertama menilai tingkat kematangan film ini!',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 12),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.accentYellow,
                        foregroundColor: Colors.black,
                        elevation: 0,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      icon: const Icon(Icons.add_comment_rounded, size: 16),
                      label: const Text(
                        'Beri Penilaian Pertama',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
                      ),
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        final added = await AddCommentBottomSheet.show(
                          context,
                          movieId: widget.movie.id,
                          movieTitle: _detail?.title ?? widget.movie.title,
                        );
                        if (added == true && mounted) {
                          messenger.showSnackBar(
                            const SnackBar(
                              backgroundColor: AppColors.statusFresh,
                              content: Text('Ulasan Anda berhasil dipublikasikan! 🍌'),
                              duration: Duration(seconds: 2),
                            ),
                          );
                        }
                      },
                    ),
                  ],
                ),
              )
            else
              ListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.zero,
                itemCount: comments.length,
                itemBuilder: (ctx, index) {
                  final comment = comments[index];
                  final isOwner = currentUserId != null && comment.userId == currentUserId;

                  return CommentItemTile(
                    comment: comment,
                    isOwner: isOwner,
                    onDelete: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      try {
                        await _commentService.deleteComment(
                          movieId: widget.movie.id,
                          commentId: comment.id,
                        );
                        if (mounted) {
                          messenger.showSnackBar(
                            const SnackBar(
                              backgroundColor: AppColors.surfaceCard,
                              content: Text('Ulasan berhasil dihapus.'),
                              duration: Duration(seconds: 2),
                            ),
                          );
                        }
                      } catch (e) {
                        if (mounted) {
                          messenger.showSnackBar(
                            SnackBar(
                              backgroundColor: AppColors.statusRotten,
                              content: Text(e.toString().replaceAll('Exception: ', '')),
                            ),
                          );
                        }
                      }
                    },
                  );
                },
              ),
          ],
        );
      },
    );
  }
}
