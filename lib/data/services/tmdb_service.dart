import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import '../models/genre_model.dart';
import '../models/movie_detail_model.dart';
import '../models/movie_model.dart';

class TmdbService {
  final Dio _dio;
  final String _baseUrl = 'https://api.themoviedb.org/3';

  TmdbService({Dio? dio}) : _dio = dio ?? Dio() {
    _dio.options = BaseOptions(
      baseUrl: _baseUrl,
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 15),
      headers: {
        'Accept': 'application/json',
      },
    );

    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final token = _getAuthToken();
          if (token.isEmpty) {
            debugPrint('⚠️ [TMDb Service] Token belum disetel atau .env belum dimuat.');
            handler.reject(
              DioException(
                requestOptions: options,
                type: DioExceptionType.cancel,
                message: 'TMDB auth token (tmdb_auth) belum disetel di .env',
              ),
            );
            return;
          }
          options.headers['Authorization'] = 'Bearer $token';

          // [TMDB AUTH - DUAL AUTHENTICATION]
          // Selain mengirim Bearer token di header, query parameter api_key juga disertakan
          // agar request tetap tembus di jaringan seluler/HP yang memfilter header Authorization.
          final apiKey = (dotenv.env['TMDB_API_KEY'] ?? '8a27e875131ffaa586423079b525ad27').trim();
          if (apiKey.isNotEmpty) {
            options.queryParameters['api_key'] = apiKey;
          }

          handler.next(options);
        },
      ),
    );
  }

  /// Membaca token autentikasi TMDb dari environment (.env) tanpa hardcoded fallback.
  String _getAuthToken() {
    if (!dotenv.isInitialized) return '';
    return (dotenv.env['tmdb_auth'] ??
            dotenv.env['TMDB_AUTH'] ??
            dotenv.env['TMDB_API_KEY'] ??
            dotenv.env['TMDB_TOKEN'] ??
            '').trim();
  }

  Future<List<MovieModel>> getTrendingMovies() async {
    try {
      final response = await _dio.get(
        '/trending/movie/week',
        queryParameters: {'language': 'id-ID'},
      );
      final results = response.data['results'] as List<dynamic>? ?? [];
      return results.map((m) => MovieModel.fromJson(m as Map<String, dynamic>)).toList();
    } catch (e) {
      debugPrint('❌ [TMDb Error] getTrendingMovies: $e');
      return [];
    }
  }

  Future<List<MovieModel>> getNowPlayingMovies({int page = 1}) async {
    try {
      final response = await _dio.get(
        '/movie/now_playing',
        queryParameters: {
          'language': 'id-ID',
          'region': 'ID',
          'page': page,
        },
      );
      final results = response.data['results'] as List<dynamic>? ?? [];
      return results.map((m) => MovieModel.fromJson(m as Map<String, dynamic>)).toList();
    } catch (e) {
      debugPrint('❌ [TMDb Error] getNowPlayingMovies: $e');
      return [];
    }
  }

  Future<List<MovieModel>> getPopularMovies({int page = 1}) async {
    try {
      final response = await _dio.get(
        '/movie/popular',
        queryParameters: {
          'language': 'id-ID',
          'page': page,
        },
      );
      final results = response.data['results'] as List<dynamic>? ?? [];
      return results.map((m) => MovieModel.fromJson(m as Map<String, dynamic>)).toList();
    } catch (e) {
      debugPrint('❌ [TMDb Error] getPopularMovies: $e');
      return [];
    }
  }

  Future<List<MovieModel>> getTopRatedMovies({int page = 1}) async {
    try {
      final response = await _dio.get(
        '/movie/top_rated',
        queryParameters: {
          'language': 'id-ID',
          'page': page,
        },
      );
      final results = response.data['results'] as List<dynamic>? ?? [];
      return results.map((m) => MovieModel.fromJson(m as Map<String, dynamic>)).toList();
    } catch (e) {
      debugPrint('❌ [TMDb Error] getTopRatedMovies: $e');
      return [];
    }
  }

  Future<List<MovieModel>> getUpcomingMovies({int page = 1}) async {
    try {
      final response = await _dio.get(
        '/movie/upcoming',
        queryParameters: {
          'language': 'id-ID',
          'region': 'ID',
          'page': page,
        },
      );
      final results = response.data['results'] as List<dynamic>? ?? [];
      return results.map((m) => MovieModel.fromJson(m as Map<String, dynamic>)).toList();
    } catch (e) {
      debugPrint('❌ [TMDb Error] getUpcomingMovies: $e');
      return [];
    }
  }

  Future<List<MovieModel>> getMoviesByGenre({required int genreId, int page = 1}) async {
    try {
      final response = await _dio.get(
        '/discover/movie',
        queryParameters: {
          'language': 'id-ID',
          'with_genres': genreId,
          'sort_by': 'popularity.desc',
          'page': page,
        },
      );
      final results = response.data['results'] as List<dynamic>? ?? [];
      return results.map((m) => MovieModel.fromJson(m as Map<String, dynamic>)).toList();
    } catch (e) {
      debugPrint('❌ [TMDb Error] getMoviesByGenre: $e');
      return [];
    }
  }

  Future<List<MovieModel>> searchMovies(String query, {int page = 1}) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) return [];

    try {
      final response = await _dio.get(
        '/search/movie',
        queryParameters: {
          'language': 'id-ID',
          'query': cleanQuery,
          'page': page,
          'include_adult': false,
        },
      );
      final results = response.data['results'] as List<dynamic>? ?? [];
      return results.map((m) => MovieModel.fromJson(m as Map<String, dynamic>)).toList();
    } catch (e) {
      debugPrint('❌ [TMDb Error] searchMovies: $e');
      return [];
    }
  }

  Future<MovieDetailModel?> getMovieDetail(int movieId) async {
    try {
      final response = await _dio.get(
        '/movie/$movieId',
        queryParameters: {
          'language': 'id-ID',
          'append_to_response': 'videos,credits',
        },
      );
      var detail = MovieDetailModel.fromJson(response.data as Map<String, dynamic>);

      // [TRAILER - AUTO FALLBACK VIDEO]
      // Saat mengambil detail dengan language=id-ID, TMDb sering mengembalikan videos kosong
      // karena mayoritas trailer resmi didaftarkan dengan bahasa global (en-US).
      // Jika daftar video kosong atau tidak ada trailer utama, lakukan request ulang ke
      // endpoint /movie/{id}/videos tanpa filter bahasa agar trailer tetap tersedia.
      if (detail.videos.isEmpty || detail.mainTrailer == null) { // Cek apakah video masih kosong atau belum ada trailer utama
        try {
          final videoResponse = await _dio.get('/movie/$movieId/videos'); // Request khusus daftar video tanpa filter bahasa
          final videoList = (videoResponse.data['results'] as List<dynamic>?) // Ambil array 'results' dari respon JSON
                  ?.map((v) => VideoModel.fromJson(v as Map<String, dynamic>)) // Ubah tiap item JSON menjadi VideoModel
                  .toList() ?? // Konversi ke List<VideoModel>
              []; // Fallback ke list kosong jika hasilnya null
          if (videoList.isNotEmpty) { // Jika daftar video global ditemukan
            detail = detail.copyWith(videos: videoList); // Perbarui object detail dengan daftar video baru tersebut
          }
        } catch (videoError) { // Tangkap error jaringan agar aplikasi tidak crash (Zero Crash Policy)
          debugPrint('⚠️ [TMDb Warning] Gagal fetch video fallback: $videoError'); // Cetak log peringatan di debug console
        }
      }

      // Jika sinopsis Bahasa Indonesia kosong, ambil sinopsis Bahasa Inggris (en-US) sebagai fallback
      if (detail.overview.trim().isEmpty) {
        try {
          final enResponse = await _dio.get(
            '/movie/$movieId',
            queryParameters: {
              'language': 'en-US',
            },
          );
          final enOverview = (enResponse.data['overview'] as String? ?? '').trim();
          if (enOverview.isNotEmpty) {
            return detail.copyWith(
              overview: enOverview,
              isFromEnglishFallback: true,
            );
          }
        } catch (_) {}
      }

      return detail;
    } catch (e) {
      debugPrint('⚠️ [TMDb Warning] getMovieDetail (id-ID) gagal ($e), mencoba fallback en-US...');
      // Fallback mengambil data en-US jika request id-ID gagal total
      try {
        final fallbackResponse = await _dio.get(
          '/movie/$movieId',
          queryParameters: {
            'language': 'en-US',
            'append_to_response': 'videos,credits',
          },
        );
        var detail = MovieDetailModel.fromJson(fallbackResponse.data as Map<String, dynamic>);

        // [TRAILER - FALLBACK VIDEO PADA MODE EN-US]
        // Sama seperti di atas: memastikan daftar video/trailer tetap terisi dari
        // endpoint /movie/{id}/videos jika hasil append_to_response belum memiliki trailer.
        if (detail.videos.isEmpty || detail.mainTrailer == null) {
          try {
            final videoResponse = await _dio.get('/movie/$movieId/videos');
            final videoList = (videoResponse.data['results'] as List<dynamic>?)
                    ?.map((v) => VideoModel.fromJson(v as Map<String, dynamic>))
                    .toList() ??
                [];
            if (videoList.isNotEmpty) {
              detail = detail.copyWith(videos: videoList);
            }
          } catch (_) {}
        }

        return detail.copyWith(isFromEnglishFallback: true);
      } catch (e2) {
        debugPrint('❌ [TMDb Error] getMovieDetail fallback en-US juga gagal: $e2');
        return null;
      }
    }
  }

  Future<List<GenreModel>> getGenres() async {
    try {
      final response = await _dio.get(
        '/genre/movie/list',
        queryParameters: {'language': 'id-ID'},
      );
      final genres = response.data['genres'] as List<dynamic>? ?? [];
      if (genres.isEmpty) return GenreModel.defaultGenres;
      return genres.map((g) => GenreModel.fromJson(g as Map<String, dynamic>)).toList();
    } catch (e) {
      debugPrint('❌ [TMDb Error] getGenres: $e');
      return GenreModel.defaultGenres;
    }
  }
}
