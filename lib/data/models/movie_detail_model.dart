import 'genre_model.dart';

// [TRAILER - MODEL DATA VIDEO]
// Menyimpan informasi satu item video/trailer yang didapat dari API TMDb.
class VideoModel {
  final String id;       // ID unik item video dari TMDb
  final String key;      // Kode unik video YouTube (misal: "Way9Dexny3w" untuk URL youtube.com/watch?v=...)
  final String name;     // Judul video (misal: "Official Trailer")
  final String site;     // Platform sumber video (contoh: "YouTube")
  final String type;     // Jenis video (contoh: "Trailer", "Teaser", "Clip")
  final bool official;   // Penanda apakah video ini resmi dari studio/distributor

  const VideoModel({
    required this.id,
    required this.key,
    required this.name,
    required this.site,
    required this.type,
    required this.official,
  });

  bool get isYouTube => site.toLowerCase() == 'youtube'; // Cek apakah video berasal dari YouTube
  bool get isTrailer => type.toLowerCase() == 'trailer'; // Cek apakah tipe videonya adalah Trailer

  // Mengubah JSON mentah dari TMDb menjadi objek VideoModel
  factory VideoModel.fromJson(Map<String, dynamic> json) {
    return VideoModel(
      id: json['id'] as String? ?? '',
      key: json['key'] as String? ?? '',
      name: json['name'] as String? ?? 'Trailer',
      site: json['site'] as String? ?? '',
      type: json['type'] as String? ?? '',
      official: json['official'] as bool? ?? false,
    );
  }
}

class CastModel {
  final int id;
  final String name;
  final String character;
  final String? profilePath;

  const CastModel({
    required this.id,
    required this.name,
    required this.character,
    this.profilePath,
  });

  String get profileUrl => profilePath != null && profilePath!.isNotEmpty
      ? 'https://image.tmdb.org/t/p/w185$profilePath'
      : '';

  factory CastModel.fromJson(Map<String, dynamic> json) {
    return CastModel(
      id: json['id'] as int? ?? 0,
      name: json['name'] as String? ?? 'Aktor',
      character: json['character'] as String? ?? '',
      profilePath: json['profile_path'] as String?,
    );
  }
}

class MovieDetailModel {
  final int id;
  final String title;
  final String overview;
  final String? posterPath;
  final String? backdropPath;
  final double voteAverage;
  final int voteCount;
  final String releaseDate;
  final int runtime; // dalam menit
  final String status;
  final String tagline;
  final List<GenreModel> genres;
  final List<VideoModel> videos;
  final List<CastModel> cast;
  final bool isFromEnglishFallback;

  const MovieDetailModel({
    required this.id,
    required this.title,
    required this.overview,
    this.posterPath,
    this.backdropPath,
    required this.voteAverage,
    required this.voteCount,
    required this.releaseDate,
    required this.runtime,
    required this.status,
    required this.tagline,
    required this.genres,
    required this.videos,
    required this.cast,
    this.isFromEnglishFallback = false,
  });

  MovieDetailModel copyWith({
    int? id,
    String? title,
    String? overview,
    String? posterPath,
    String? backdropPath,
    double? voteAverage,
    int? voteCount,
    String? releaseDate,
    int? runtime,
    String? status,
    String? tagline,
    List<GenreModel>? genres,
    List<VideoModel>? videos,
    List<CastModel>? cast,
    bool? isFromEnglishFallback,
  }) {
    return MovieDetailModel(
      id: id ?? this.id,
      title: title ?? this.title,
      overview: overview ?? this.overview,
      posterPath: posterPath ?? this.posterPath,
      backdropPath: backdropPath ?? this.backdropPath,
      voteAverage: voteAverage ?? this.voteAverage,
      voteCount: voteCount ?? this.voteCount,
      releaseDate: releaseDate ?? this.releaseDate,
      runtime: runtime ?? this.runtime,
      status: status ?? this.status,
      tagline: tagline ?? this.tagline,
      genres: genres ?? this.genres,
      videos: videos ?? this.videos,
      cast: cast ?? this.cast,
      isFromEnglishFallback: isFromEnglishFallback ?? this.isFromEnglishFallback,
    );
  }

  String get posterUrl => posterPath != null && posterPath!.isNotEmpty
      ? 'https://image.tmdb.org/t/p/w500$posterPath'
      : '';

  String get backdropUrl => backdropPath != null && backdropPath!.isNotEmpty
      ? 'https://image.tmdb.org/t/p/w780$backdropPath'
      : '';

  String get releaseYear {
    if (releaseDate.isEmpty) return '';
    return releaseDate.split('-').first;
  }

  String get formattedDuration {
    if (runtime <= 0) return 'N/A';
    final hours = runtime ~/ 60;
    final minutes = runtime % 60;
    if (hours > 0) {
      return '${hours}j ${minutes}m';
    }
    return '${minutes}m';
  }

  // [TRAILER - SELEKSI TRAILER UTAMA]
  // Memfilter hanya video dari YouTube, lalu memprioritaskan:
  // 1) Trailer resmi (type == 'Trailer' & official == true)
  // 2) Trailer non-official jika tidak ada yang resmi
  // 3) Video YouTube pertama (mis. Teaser/Clip) sebagai cadangan terakhir
  VideoModel? get mainTrailer {
    final youTubeVideos = videos.where((v) => v.isYouTube).toList(); // Ambil video yang hanya dari YouTube
    if (youTubeVideos.isEmpty) return null; // Jika tidak ada video YouTube, kembalikan null (aman dari crash)

    // Prioritas 1: Cari video dengan tipe Trailer DAN status official == true
    final officialTrailer = youTubeVideos.firstWhere(
      (v) => v.isTrailer && v.official,
      // Prioritas 2: Jika tidak ada yang official, cari Trailer biasa
      orElse: () => youTubeVideos.firstWhere(
        (v) => v.isTrailer,
        // Prioritas 3: Jika tidak ada Trailer sama sekali, ambil video YouTube pertama (mis. Teaser/Clip)
        orElse: () => youTubeVideos.first,
      ),
    );
    return officialTrailer; // Kembalikan video trailer terbaik yang terpilih
  }

  factory MovieDetailModel.fromJson(Map<String, dynamic> json) {
    final genreList = (json['genres'] as List<dynamic>?)
            ?.map((g) => GenreModel.fromJson(g as Map<String, dynamic>))
            .toList() ??
        [];

    final videoResults = (json['videos']?['results'] as List<dynamic>?)
            ?.map((v) => VideoModel.fromJson(v as Map<String, dynamic>))
            .toList() ??
        [];

    final castResults = (json['credits']?['cast'] as List<dynamic>?)
            ?.map((c) => CastModel.fromJson(c as Map<String, dynamic>))
            .toList() ??
        [];

    return MovieDetailModel(
      id: json['id'] as int? ?? 0,
      title: json['title'] as String? ?? 'Tanpa Judul',
      overview: json['overview'] as String? ?? '',
      posterPath: json['poster_path'] as String?,
      backdropPath: json['backdrop_path'] as String?,
      voteAverage: (json['vote_average'] as num?)?.toDouble() ?? 0.0,
      voteCount: json['vote_count'] as int? ?? 0,
      releaseDate: json['release_date'] as String? ?? '',
      runtime: json['runtime'] as int? ?? 0,
      status: json['status'] as String? ?? 'Released',
      tagline: json['tagline'] as String? ?? '',
      genres: genreList,
      videos: videoResults,
      cast: castResults,
    );
  }
}
