import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart';

import 'code_auto_indent_formatter.dart';
import 'code_evaluator.dart';
import 'database/database_platform.dart';
import 'screens/about_page.dart';

final ValueNotifier<int> progressDataVersion = ValueNotifier<int>(0);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final appSettings = AppSettingsController();
  final startup = _initializeApp(appSettings);

  runApp(LexiFlipApp(settings: appSettings, startup: startup));
}

Future<void> _initializeApp(AppSettingsController settings) async {
  try {
    await DatabaseHelper.instance.initDatabase();
    await settings.load();
  } catch (error, stackTrace) {
    _logDatabaseError(
      'Gagal menginisialisasi database atau preferensi',
      error,
      stackTrace,
    );
    rethrow;
  }
}

void _logDatabaseError(String operation, Object error, StackTrace stackTrace) {
  debugPrint('$operation: $error\n$stackTrace');
}

Future<T> _withDatabaseErrorLogging<T>(
  String operation,
  Future<T> Function() run,
) async {
  try {
    return await run();
  } catch (error, stackTrace) {
    _logDatabaseError(operation, error, stackTrace);
    rethrow;
  }
}

class LexiColors {
  static const primary = Color(0xFF347FE0);
  static const secondary = Color(0xFF5B9DED);
  static const softBlue = Color(0xFFDCEEFF);
  static const iceBlue = Color(0xFFF0F7FF);
  static const background = Color(0xFFF7FAFF);
  static const darkText = Color(0xFF233B57);
  static const secondaryText = Color(0xFF8293A8);
  static const success = Color(0xFF36B37E);
  static const warning = Color(0xFFF5B942);
  static const error = Color(0xFFE76565);
}

class LexiCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;
  final VoidCallback? onTap;

  const LexiCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.color,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final card = Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFE3EFFB)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x120F3F67),
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: child,
    );

    if (onTap == null) return card;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: card,
      ),
    );
  }
}

class LexiPageHeader extends StatelessWidget {
  final String title;
  final String? subtitle;
  final Widget? trailing;

  const LexiPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [LexiColors.primary, Color(0xFF70B5F5)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(28),
          bottomRight: Radius.circular(28),
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      subtitle!,
                      style: const TextStyle(
                        color: Color(0xFFEAF4FF),
                        fontSize: 14,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

// ============================================================
// DATABASE
// ============================================================

class DatabaseHelper {
  DatabaseHelper._() : _databasePathOverride = null;

  @visibleForTesting
  DatabaseHelper.forTesting(String databasePath)
    : _databasePathOverride = databasePath;

  static final DatabaseHelper instance = DatabaseHelper._();

  static int userId = 0;
  static const String databaseName = 'lexiflip.db';

  final String? _databasePathOverride;

  Database? _database;
  Future<void>? _initialization;

  Future<void> initDatabase() {
    return _initialization ??= _openDatabase().catchError((
      Object error,
      StackTrace stackTrace,
    ) {
      _initialization = null;
      Error.throwWithStackTrace(error, stackTrace);
    });
  }

  Future<void> _openDatabase() async {
    await initializeDatabasePlatform();
    final databasePath =
        _databasePathOverride ?? await databasePathFor(databaseName);

    _database = await openDatabase(
      databasePath,
      version: 5,
      onCreate: (db, version) async {
        await _createTables(db);
        await _seedDatabase(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 3) {
          await _ensureAuthSchema(db);
        }
        if (oldVersion < 4) {
          await _createAppPreferencesTable(db);
        }
        if (oldVersion < 5) {
          await _createMateriProgressTable(db);
        }
      },
    );
  }

  Future<void> _createAppPreferencesTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS preferensi_aplikasi (
        kunci TEXT PRIMARY KEY,
        nilai TEXT NOT NULL
      )
    ''');
  }

  Future<void> _createMateriProgressTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS log_materi (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        pengguna_id INTEGER NOT NULL,
        materi_id INTEGER NOT NULL,
        tanggal TEXT NOT NULL,
        UNIQUE (pengguna_id, materi_id)
      )
    ''');
  }

  Future<void> _ensureAuthSchema(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS pengguna (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        nama TEXT NOT NULL,
        username TEXT,
        salt TEXT,
        password_hash TEXT
      )
    ''');

    final columns = await db.rawQuery('PRAGMA table_info(pengguna)');
    final columnNames = columns
        .map((column) => column['name'] as String)
        .toSet();

    if (!columnNames.contains('nama')) {
      await db.execute(
        "ALTER TABLE pengguna ADD COLUMN nama TEXT NOT NULL DEFAULT ''",
      );
    }
    if (!columnNames.contains('username')) {
      await db.execute('ALTER TABLE pengguna ADD COLUMN username TEXT');
    }
    if (!columnNames.contains('salt')) {
      await db.execute('ALTER TABLE pengguna ADD COLUMN salt TEXT');
    }
    if (!columnNames.contains('password_hash')) {
      await db.execute('ALTER TABLE pengguna ADD COLUMN password_hash TEXT');
    }

    await db.execute('''
      CREATE TABLE IF NOT EXISTS sesi_login (
        id INTEGER PRIMARY KEY CHECK (id = 1),
        pengguna_id INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE UNIQUE INDEX IF NOT EXISTS idx_pengguna_username
      ON pengguna(username)
    ''');
  }

  Future<void> _createTables(Database db) async {
    await _ensureAuthSchema(db);
    await _createAppPreferencesTable(db);
    await _createMateriProgressTable(db);

    await db.execute('''
      CREATE TABLE bab (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        judul TEXT NOT NULL,
        deskripsi TEXT NOT NULL,
        urutan INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE materi (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        bab_id INTEGER NOT NULL,
        judul TEXT NOT NULL,
        isi TEXT NOT NULL,
        contoh TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE flashcard (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        bab_id INTEGER NOT NULL,
        pertanyaan TEXT NOT NULL,
        jawaban TEXT NOT NULL,
        contoh TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE latihan_kode (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        bab_id INTEGER NOT NULL,
        instruksi TEXT NOT NULL,
        contoh TEXT NOT NULL,
        template TEXT NOT NULL,
        kunci TEXT NOT NULL,
        output TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE hasil_latihan (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        pengguna_id INTEGER NOT NULL,
        latihan_id INTEGER NOT NULL,
        kode TEXT NOT NULL,
        status TEXT NOT NULL,
        keterangan TEXT NOT NULL,
        tanggal TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE log_belajar (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        pengguna_id INTEGER NOT NULL,
        flashcard_id INTEGER NOT NULL,
        status TEXT NOT NULL,
        tanggal TEXT NOT NULL
      )
    ''');
  }

  Future<Map<String, String>> getAppPreferences() async {
    final rows = await database.query('preferensi_aplikasi');
    return {
      for (final row in rows) row['kunci'] as String: row['nilai'] as String,
    };
  }

  Future<void> saveAppPreference({
    required String key,
    required String value,
  }) async {
    await database.insert('preferensi_aplikasi', {
      'kunci': key,
      'nilai': value,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<Set<int>> getMateriSelesaiIds({required List<int> materiIds}) async {
    if (userId == 0 || materiIds.isEmpty) return {};

    final placeholders = List.filled(materiIds.length, '?').join(', ');
    final rows = await database.rawQuery(
      '''
      SELECT materi_id
      FROM log_materi
      WHERE pengguna_id = ?
        AND materi_id IN ($placeholders)
      ''',
      [userId, ...materiIds],
    );
    return rows.map((row) => row['materi_id'] as int).toSet();
  }

  Future<void> tandaiMateriSelesai({required int materiId}) async {
    if (userId == 0) {
      throw StateError('Tidak ada pengguna yang sedang login.');
    }

    await database.insert('log_materi', {
      'pengguna_id': userId,
      'materi_id': materiId,
      'tanggal': DateTime.now().toIso8601String(),
    }, conflictAlgorithm: ConflictAlgorithm.ignore);
    progressDataVersion.value++;
  }

  Future<void> _seedDatabase(Database db) async {
    final count =
        Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM bab')) ??
        0;

    if (count > 0) return;

    const babData = [
      {
        'judul': 'Variabel',
        'deskripsi': 'Mempelajari variabel untuk menyimpan data.',
        'urutan': 1,
      },
      {
        'judul': 'Tipe Data',
        'deskripsi': 'Mengenal jenis data dasar dalam C++.',
        'urutan': 2,
      },
      {
        'judul': 'Percabangan',
        'deskripsi': 'Mempelajari if dan else.',
        'urutan': 3,
      },
      {
        'judul': 'Perulangan',
        'deskripsi': 'Mempelajari for dan while.',
        'urutan': 4,
      },
      {
        'judul': 'Struktur Data',
        'deskripsi': 'Mempelajari array sederhana.',
        'urutan': 5,
      },
    ];

    for (final bab in babData) {
      await db.insert('bab', bab);
    }

    const materi = [
      // BAB 1: VARIABEL
      {
        'bab_id': 1,
        'judul': '1. Pengertian Variabel',
        'isi': 'Variabel adalah tempat untuk menyimpan data di dalam program. Data tersebut disimpan menggunakan nama tertentu agar dapat dipanggil dan digunakan kembali. Dalam C++, variabel harus memiliki tipe data dan nama sebelum digunakan.',
        'contoh': 'int umur = 20;',
      },
      {
        'bab_id': 1,
        'judul': '2. Deklarasi Variabel',
        'isi': 'Deklarasi adalah proses mengenalkan variabel kepada program. Deklarasi dilakukan dengan menentukan tipe data dan nama variabel.',
        'contoh': 'int umur;\numur = 20;',
      },
      {
        'bab_id': 1,
        'judul': '3. Inisialisasi Variabel',
        'isi': 'Inisialisasi adalah pemberian nilai awal pada variabel. Nilai variabel dapat diubah selama program berjalan jika tipe datanya sesuai.',
        'contoh': 'int nilai = 80;\nnilai = 90;',
      },
      {
        'bab_id': 1,
        'judul': '4. Aturan Penamaan Variabel',
        'isi': 'Nama variabel dapat menggunakan huruf, angka, dan garis bawah. Nama tidak boleh diawali angka atau menggunakan kata kunci C++. Huruf besar dan kecil dibedakan.',
        'contoh': 'int nilaiSiswa = 90;\nint jumlah_barang = 5;',
      },
      {
        'bab_id': 1,
        'judul': '5. Konstanta',
        'isi': 'Konstanta adalah nilai yang tidak boleh diubah setelah ditetapkan. Kata kunci const digunakan untuk membuat konstanta.',
        'contoh': 'const double phi = 3.14159;',
      },

      // BAB 2: TIPE DATA
      {
        'bab_id': 2,
        'judul': '1. Pengertian Tipe Data',
        'isi': 'Tipe data menentukan jenis nilai yang dapat disimpan oleh variabel. Pemilihan tipe data membantu program mengolah data dengan benar.',
        'contoh': 'int umur = 20;\ndouble tinggi = 165.5;',
      },
      {
        'bab_id': 2,
        'judul': '2. Tipe Data Integer',
        'isi': 'Tipe int digunakan untuk menyimpan bilangan bulat, baik positif, negatif, maupun nol.',
        'contoh': 'int jumlahSiswa = 32;\nint suhu = -5;',
      },
      {
        'bab_id': 2,
        'judul': '3. Tipe Data Float dan Double',
        'isi': 'Float dan double digunakan untuk menyimpan bilangan pecahan. Double umumnya memiliki presisi lebih tinggi daripada float.',
        'contoh': 'float berat = 52.5f;\ndouble rataRata = 87.75;',
      },
      {
        'bab_id': 2,
        'judul': '4. Tipe Data Char dan String',
        'isi': 'Char menyimpan satu karakter dengan tanda petik tunggal. String menyimpan rangkaian karakter dengan tanda petik ganda. String memerlukan pustaka string.',
        'contoh':
            '#include <string>\nchar kelas = \'A\';\nstring nama = "Budi";',
      },
      {
        'bab_id': 2,
        'judul': '5. Tipe Data Boolean',
        'isi': 'Tipe bool menyimpan nilai logika true atau false. Tipe ini sering digunakan dalam percabangan dan perulangan.',
        'contoh': 'bool lulus = true;',
      },

      // BAB 3: PERCABANGAN
      {
        'bab_id': 3,
        'judul': '1. Pengertian Percabangan',
        'isi': 'Percabangan memungkinkan program memilih tindakan berdasarkan kondisi. Jika kondisi benar, blok kode dijalankan.',
        'contoh': 'if (nilai >= 75) {\n  cout << "Lulus";\n}',
      },
      {
        'bab_id': 3,
        'judul': '2. Percabangan if',
        'isi': 'Pernyataan if menjalankan blok kode hanya ketika kondisi bernilai benar. Jika kondisi salah, blok tersebut dilewati.',
        'contoh': 'if (umur >= 17) {\n  cout << "Boleh membuat KTP";\n}',
      },
      {
        'bab_id': 3,
        'judul': '3. Percabangan if-else',
        'isi': 'If-else menyediakan dua pilihan tindakan. If berjalan ketika kondisi benar, sedangkan else berjalan ketika kondisi salah.',
        'contoh': 'if (nilai >= 75) {\n  cout << "Lulus";\n} else {\n  cout << "Remedial";\n}',
      },
      {
        'bab_id': 3,
        'judul': '4. Percabangan else-if',
        'isi': 'Else-if digunakan untuk memeriksa beberapa kondisi secara berurutan. Jika tidak ada kondisi yang benar, blok else dapat dijalankan.',
        'contoh': 'if (nilai >= 90) {\n  cout << "A";\n} else if (nilai >= 80) {\n  cout << "B";\n} else {\n  cout << "C";\n}',
      },
      {
        'bab_id': 3,
        'judul': '5. Operator Logika',
        'isi': 'Operator && berarti dan, || berarti atau, sedangkan ! berarti bukan. Operator ini digunakan untuk menggabungkan atau membalik kondisi.',
        'contoh': 'if (nilai >= 75 && hadir >= 80) {\n  cout << "Lulus";\n}',
      },

      // BAB 4: PERULANGAN
      {
        'bab_id': 4,
        'judul': '1. Pengertian Perulangan',
        'isi': 'Perulangan digunakan untuk menjalankan perintah berkali-kali. Jenis yang umum dipelajari adalah for, while, dan do-while.',
        'contoh': 'for (int i = 0; i < 5; i++) {\n  cout << i << endl;\n}',
      },
      {
        'bab_id': 4,
        'judul': '2. Perulangan for',
        'isi': 'For cocok digunakan ketika jumlah pengulangan diketahui. Inisialisasi menentukan nilai awal, kondisi menentukan kapan perulangan berjalan, dan perubahan memperbarui penghitung.',
        'contoh': 'for (int i = 1; i <= 5; i++) {\n  cout << i << endl;\n}',
      },
      {
        'bab_id': 4,
        'judul': '3. Perulangan while',
        'isi': 'While memeriksa kondisi sebelum menjalankan kode. Jika kondisi awal salah, blok tidak dijalankan. Pastikan kondisi dapat berubah agar tidak terjadi perulangan tanpa akhir.',
        'contoh':
            'int i = 1;\nwhile (i <= 5) {\n  cout << i << endl;\n  i++;\n}',
      },
      {
        'bab_id': 4,
        'judul': '4. Perulangan do-while',
        'isi': 'Do-while menjalankan blok kode terlebih dahulu, kemudian memeriksa kondisi. Karena itu, kode dijalankan minimal satu kali.',
        'contoh':
            'int i = 1;\ndo {\n  cout << i << endl;\n  i++;\n} while (i <= 5);',
      },
      {
        'bab_id': 4,
        'judul': '5. Menghentikan Perulangan',
        'isi': 'Break menghentikan perulangan secara langsung. Continue melewati sisa perintah pada putaran saat ini dan melanjutkan putaran berikutnya.',
        'contoh': 'for (int i = 1; i <= 5; i++) {\n  if (i == 3) continue;\n  cout << i << endl;\n}',
      },

      // BAB 5: STRUKTUR DATA
      {
        'bab_id': 5,
        'judul': '1. Pengertian Array',
        'isi': 'Array adalah struktur data yang menyimpan sejumlah elemen dengan tipe data sama dalam satu nama variabel. Setiap elemen diakses menggunakan indeks.',
        'contoh': 'int angka[3] = {10, 20, 30};',
      },
      {
        'bab_id': 5,
        'judul': '2. Indeks Array',
        'isi': 'Indeks array C++ dimulai dari 0. Array berukuran 3 memiliki indeks 0, 1, dan 2. Mengakses indeks di luar batas array dapat menyebabkan perilaku tidak terduga.',
        'contoh': 'int angka[3] = {10, 20, 30};\ncout << angka[0]; // 10',
      },
      {
        'bab_id': 5,
        'judul': '3. Mengubah Elemen Array',
        'isi': 'Elemen array dapat dibaca atau diubah menggunakan indeks. Perubahan dilakukan dengan memberikan nilai baru pada posisi yang ditentukan.',
        'contoh': 'int angka[3] = {10, 20, 30};\nangka[1] = 50;',
      },
      {
        'bab_id': 5,
        'judul': '4. Array dan Perulangan',
        'isi': 'Perulangan dapat digunakan untuk membaca seluruh elemen array. Indeks dimulai dari 0 sampai kurang dari jumlah elemen.',
        'contoh': 'int angka[3] = {10, 20, 30};\nfor (int i = 0; i < 3; i++) {\n  cout << angka[i] << endl;\n}',
      },
      {
        'bab_id': 5,
        'judul': '5. Array Dua Dimensi',
        'isi': 'Array dua dimensi menyimpan data dalam bentuk baris dan kolom, seperti tabel. Setiap elemen diakses menggunakan indeks baris dan kolom.',
        'contoh': 'int nilai[2][2] = {{80, 90}, {75, 85}};\ncout << nilai[0][1]; // 90',
      },
    ];

    for (final item in materi) {
      await db.insert('materi', item);
    }

    const flashcards = [
      // BAB 1: VARIABEL
      {
        'bab_id': 1,
        'pertanyaan': 'Apa yang dimaksud dengan variabel?',
        'jawaban': 'Tempat untuk menyimpan data atau nilai yang memiliki nama dan tipe data.',
        'contoh': 'int umur = 20;',
      },
      {
        'bab_id': 1,
        'pertanyaan': 'Apa perbedaan deklarasi dan inisialisasi?',
        'jawaban': 'Deklarasi mengenalkan variabel. Inisialisasi memberikan nilai awal kepada variabel.',
        'contoh': 'int umur; // deklarasi\numur = 20; // pemberian nilai',
      },
      {
        'bab_id': 1,
        'pertanyaan': 'Bagaimana cara mengubah nilai variabel?',
        'jawaban': 'Berikan nilai baru menggunakan operator penugasan = selama tipe datanya sesuai.',
        'contoh': 'int nilai = 80;\nnilai = 90;',
      },
      {
        'bab_id': 1,
        'pertanyaan': 'Apakah nama variabel boleh diawali angka?',
        'jawaban': 'Tidak. Nama variabel tidak boleh diawali angka dan tidak boleh menggunakan kata kunci C++.',
        'contoh': 'int nilai1 = 80; // benar',
      },
      {
        'bab_id': 1,
        'pertanyaan': 'Apa fungsi const?',
        'jawaban': 'Membuat variabel yang nilainya tidak dapat diubah setelah diinisialisasi.',
        'contoh': 'const double phi = 3.14159;',
      },

      // BAB 2: TIPE DATA
      {
        'bab_id': 2,
        'pertanyaan': 'Apa fungsi tipe data?',
        'jawaban': 'Menentukan jenis nilai yang dapat disimpan dan diolah oleh variabel.',
        'contoh': 'int umur = 20;',
      },
      {
        'bab_id': 2,
        'pertanyaan': 'Untuk apa tipe int digunakan?',
        'jawaban': 'Untuk menyimpan bilangan bulat, seperti jumlah siswa atau umur dalam tahun.',
        'contoh': 'int jumlahSiswa = 32;',
      },
      {
        'bab_id': 2,
        'pertanyaan': 'Apa perbedaan float dan double?',
        'jawaban': 'Keduanya menyimpan bilangan pecahan, tetapi double umumnya memiliki presisi lebih tinggi.',
        'contoh': 'float berat = 52.5f;\ndouble nilai = 87.75;',
      },
      {
        'bab_id': 2,
        'pertanyaan': 'Apa perbedaan char dan string?',
        'jawaban': 'Char menyimpan satu karakter, sedangkan string menyimpan rangkaian karakter.',
        'contoh': 'char kelas = \'A\';\nstring nama = "Budi";',
      },
      {
        'bab_id': 2,
        'pertanyaan': 'Nilai apa yang disimpan oleh bool?',
        'jawaban': 'Nilai logika true atau false.',
        'contoh': 'bool lulus = true;',
      },

      // BAB 3: PERCABANGAN
      {
        'bab_id': 3,
        'pertanyaan': 'Apa fungsi percabangan?',
        'jawaban':
            'Memilih tindakan yang dijalankan berdasarkan kondisi tertentu.',
        'contoh': 'if (nilai >= 75) {\n  cout << "Lulus";\n}',
      },
      {
        'bab_id': 3,
        'pertanyaan': 'Kapan blok if dijalankan?',
        'jawaban': 'Ketika kondisi yang diperiksa bernilai benar atau true.',
        'contoh': 'if (umur >= 17) {\n  cout << "Dewasa";\n}',
      },
      {
        'bab_id': 3,
        'pertanyaan': 'Apa fungsi else pada if-else?',
        'jawaban': 'Menjalankan pilihan alternatif ketika kondisi pada if bernilai salah.',
        'contoh': 'if (nilai >= 75) {\n  cout << "Lulus";\n} else {\n  cout << "Remedial";\n}',
      },
      {
        'bab_id': 3,
        'pertanyaan': 'Untuk apa else-if digunakan?',
        'jawaban': 'Memeriksa beberapa kondisi secara berurutan dan memilih blok yang kondisinya benar pertama kali.',
        'contoh': 'if (nilai >= 90) {\n  cout << "A";\n} else if (nilai >= 80) {\n  cout << "B";\n}',
      },
      {
        'bab_id': 3,
        'pertanyaan': 'Apa arti operator && dan ||?',
        'jawaban': '&& berarti dan; || berarti atau. Keduanya digunakan untuk menggabungkan kondisi.',
        'contoh': 'if (nilai >= 75 && hadir >= 80) {\n  cout << "Lulus";\n}',
      },

      // BAB 4: PERULANGAN
      {
        'bab_id': 4,
        'pertanyaan': 'Apa fungsi perulangan?',
        'jawaban': 'Menjalankan suatu blok kode berulang kali selama kondisi atau aturan perulangan terpenuhi.',
        'contoh': 'for (int i = 0; i < 5; i++) {\n  cout << i;\n}',
      },
      {
        'bab_id': 4,
        'pertanyaan': 'Kapan perulangan for cocok digunakan?',
        'jawaban': 'Ketika jumlah pengulangan diketahui atau dapat ditentukan dengan penghitung.',
        'contoh': 'for (int i = 1; i <= 5; i++) {\n  cout << i;\n}',
      },
      {
        'bab_id': 4,
        'pertanyaan': 'Kapan kondisi while diperiksa?',
        'jawaban': 'Sebelum blok kode dijalankan. Jika kondisi awal salah, blok tidak dijalankan.',
        'contoh': 'int i = 1;\nwhile (i <= 5) {\n  cout << i;\n  i++;\n}',
      },
      {
        'bab_id': 4,
        'pertanyaan': 'Apa keistimewaan do-while?',
        'jawaban': 'Blok kode dijalankan terlebih dahulu, sehingga selalu berlangsung minimal satu kali.',
        'contoh': 'int i = 1;\ndo {\n  cout << i;\n  i++;\n} while (i <= 5);',
      },
      {
        'bab_id': 4,
        'pertanyaan': 'Apa perbedaan break dan continue?',
        'jawaban': 'Break menghentikan perulangan; continue melewati sisa perintah pada putaran saat ini.',
        'contoh': 'if (i == 3) continue;',
      },

      // BAB 5: STRUKTUR DATA
      {
        'bab_id': 5,
        'pertanyaan': 'Apa yang dimaksud dengan array?',
        'jawaban': 'Struktur data yang menyimpan sejumlah elemen bertipe sama dengan satu nama variabel.',
        'contoh': 'int angka[3] = {10, 20, 30};',
      },
      {
        'bab_id': 5,
        'pertanyaan': 'Dari angka berapa indeks array C++ dimulai?',
        'jawaban': 'Indeks array dimulai dari 0.',
        'contoh': 'int angka[3] = {10, 20, 30};\ncout << angka[0];',
      },
      {
        'bab_id': 5,
        'pertanyaan': 'Bagaimana mengubah elemen array?',
        'jawaban': 'Gunakan nama array, indeks elemen, dan operator penugasan.',
        'contoh': 'angka[1] = 50;',
      },
      {
        'bab_id': 5,
        'pertanyaan': 'Bagaimana cara membaca semua elemen array?',
        'jawaban': 'Gunakan perulangan dan indeks dari 0 sampai kurang dari jumlah elemen.',
        'contoh': 'for (int i = 0; i < 3; i++) {\n  cout << angka[i];\n}',
      },
      {
        'bab_id': 5,
        'pertanyaan': 'Apa itu array dua dimensi?',
        'jawaban': 'Array yang menyimpan data dalam baris dan kolom dan diakses dengan dua indeks.',
        'contoh': 'int nilai[2][2] = {{80, 90}, {75, 85}};',
      },
    ];

    for (final item in flashcards) {
      await db.insert('flashcard', item);
    }

    const latihan = [
      {
        'bab_id': 1,
        'instruksi': 'Buat variabel integer bernama umur dengan nilai 20.',
        'contoh': 'int umur = 20;',
        'template': 'int umur = 20;',
        'kunci': 'int umur = 20;',
        'output': 'Variabel umur berhasil dibuat.',
      },
      {
        'bab_id': 2,
        'instruksi': 'Buat variabel double bernama nilai dengan nilai 90.5.',
        'contoh': 'double nilai = 90.5;',
        'template': 'double nilai = 90.5;',
        'kunci': 'double nilai = 90.5;',
        'output': 'Variabel nilai berhasil dibuat.',
      },
      {
        'bab_id': 3,
        'instruksi': 'Buat IF yang menampilkan Lulus jika nilai >= 75.',
        'contoh': 'if (nilai >= 75) {\n  cout << "Lulus";\n}',
        'template': 'if (nilai >= 75) {\n  cout << "Lulus";\n}',
        'kunci': 'if (nilai >= 75) {\n  cout << "Lulus";\n}',
        'output': 'Percabangan berhasil.',
      },
      {
        'bab_id': 4,
        'instruksi': 'Buat FOR untuk mencetak angka 0 sampai 4.',
        'contoh': 'for (int i = 0; i < 5; i++) {\n  cout << i;\n}',
        'template': 'for (int i = 0; i < 5; i++) {\n  cout << i;\n}',
        'kunci': 'for (int i = 0; i < 5; i++) {\n  cout << i;\n}',
        'output': 'Perulangan berhasil.',
      },
      {
        'bab_id': 5,
        'instruksi': 'Buat array integer berisi 10, 20, 30.',
        'contoh': 'int angka[3] = {10, 20, 30};',
        'template': 'int angka[3] = {10, 20, 30};',
        'kunci': 'int angka[3] = {10, 20, 30};',
        'output': 'Array berhasil dibuat.',
      },
    ];

    for (final item in latihan) {
      await db.insert('latihan_kode', item);
    }
  }

  Database get database {
    if (_database == null) {
      throw StateError('Database belum diinisialisasi.');
    }

    return _database!;
  }

  // Membuat salt acak untuk setiap akun.
  String _buatSalt() {
    final random = Random.secure();

    return List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  String _hashPassword(String password, String salt) {
    return sha256.convert(utf8.encode('$salt:$password')).toString();
  }

  Future<int> daftarAkun({
    required String nama,
    required String username,
    required String password,
  }) async {
    final namaBersih = nama.trim();
    final usernameBersih = username.trim().toLowerCase();

    if (namaBersih.isEmpty || usernameBersih.isEmpty || password.isEmpty) {
      throw ArgumentError('Nama, nama pengguna, dan kata sandi wajib diisi.');
    }

    final db = database;
    final salt = _buatSalt();

    final id = await db.transaction<int>((txn) async {
      final akunLama = await txn.query(
        'pengguna',
        columns: ['id'],
        where: 'LOWER(username) = ?',
        whereArgs: [usernameBersih],
        limit: 1,
      );

      if (akunLama.isNotEmpty) {
        throw Exception('Nama pengguna sudah digunakan.');
      }

      final penggunaId = await txn.insert('pengguna', {
        'nama': namaBersih,
        'username': usernameBersih,
        'salt': salt,
        'password_hash': _hashPassword(password, salt),
      });

      await txn.insert('sesi_login', {
        'id': 1,
        'pengguna_id': penggunaId,
      }, conflictAlgorithm: ConflictAlgorithm.replace);

      return penggunaId;
    });

    userId = id;
    return id;
  }

  Future<Map<String, Object?>?> loginAkun({
    required String username,
    required String password,
  }) async {
    final db = database;

    final hasil = await db.query(
      'pengguna',
      where: 'LOWER(username) = ?',
      whereArgs: [username.trim().toLowerCase()],
      limit: 1,
    );

    if (hasil.isEmpty) return null;

    final akun = hasil.first;
    final salt = akun['salt'] as String?;
    final passwordHash = akun['password_hash'] as String?;

    if (salt == null ||
        passwordHash == null ||
        _hashPassword(password, salt) != passwordHash) {
      return null;
    }

    final id = akun['id'] as int;
    await db.insert('sesi_login', {
      'id': 1,
      'pengguna_id': id,
    }, conflictAlgorithm: ConflictAlgorithm.replace);

    userId = id;
    return akun;
  }

  Future<Map<String, Object?>?> cekSesiLogin() async {
    final hasil = await database.rawQuery('''
      SELECT pengguna.id, pengguna.nama
      FROM sesi_login
      JOIN pengguna ON pengguna.id = sesi_login.pengguna_id
      WHERE sesi_login.id = 1
      LIMIT 1
    ''');

    if (hasil.isEmpty) return null;

    userId = hasil.first['id'] as int;
    return hasil.first;
  }

  Future<Map<String, Object?>?> getPenggunaAktif() async {
    if (userId == 0) return null;

    final hasil = await database.query(
      'pengguna',
      columns: ['id', 'nama', 'username'],
      where: 'id = ?',
      whereArgs: [userId],
      limit: 1,
    );

    if (hasil.isEmpty) return null;
    return hasil.first;
  }

  Future<void> updateNamaPengguna({required String nama}) async {
    final namaBersih = nama.trim();

    if (userId == 0) {
      throw StateError('Tidak ada pengguna yang sedang login.');
    }

    if (namaBersih.isEmpty) {
      throw ArgumentError('Nama tidak boleh kosong.');
    }

    await database.update(
      'pengguna',
      {'nama': namaBersih},
      where: 'id = ?',
      whereArgs: [userId],
    );
  }

  Future<void> logout() async {
    await database.delete('sesi_login', where: 'id = ?', whereArgs: [1]);

    userId = 0;
  }

  Future<void> simpanFlashcardStatus({
    required int flashcardId,
    required String status,
  }) async {
    await database.insert('log_belajar', {
      'pengguna_id': userId,
      'flashcard_id': flashcardId,
      'status': status,
      'tanggal': DateTime.now().toIso8601String(),
    });
    progressDataVersion.value++;
  }

  Future<List<Map<String, Object?>>> getFlashcardBelumPaham({
    required int babId,
  }) async {
    if (userId == 0) return [];

    return database.rawQuery(
      '''
      SELECT f.*
      FROM flashcard AS f
      INNER JOIN log_belajar AS terbaru
        ON terbaru.flashcard_id = f.id
       AND terbaru.pengguna_id = ?
      WHERE f.bab_id = ?
        AND terbaru.status = ?
        AND NOT EXISTS (
          SELECT 1
          FROM log_belajar AS lebih_baru
          WHERE lebih_baru.pengguna_id = terbaru.pengguna_id
            AND lebih_baru.flashcard_id = terbaru.flashcard_id
            AND lebih_baru.id > terbaru.id
        )
      ORDER BY f.id ASC
      ''',
      [userId, babId, 'Belum Paham'],
    );
  }

  Future<void> simpanHasilLatihan({
    required int latihanId,
    required String kode,
    required bool benar,
    required String keterangan,
  }) async {
    await database.insert('hasil_latihan', {
      'pengguna_id': userId,
      'latihan_id': latihanId,
      'kode': kode,
      'status': benar ? 'Benar' : 'Belum Benar',
      'keterangan': keterangan,
      'tanggal': DateTime.now().toIso8601String(),
    });
    progressDataVersion.value++;
  }
}

// ============================================================
// APP
// ============================================================

enum TextSizeOption { small, medium, large }

class AppSettingsController extends ChangeNotifier {
  ThemeMode themeMode = ThemeMode.light;
  TextSizeOption textSize = TextSizeOption.medium;

  double get textScale => switch (textSize) {
    TextSizeOption.small => 0.9,
    TextSizeOption.medium => 1,
    TextSizeOption.large => 1.15,
  };

  Future<void> load() async {
    final preferences = await DatabaseHelper.instance.getAppPreferences();
    themeMode = switch (preferences['theme_mode']) {
      'dark' => ThemeMode.dark,
      _ => ThemeMode.light,
    };
    textSize = switch (preferences['text_size']) {
      'small' => TextSizeOption.small,
      'large' => TextSizeOption.large,
      _ => TextSizeOption.medium,
    };
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode value) async {
    await DatabaseHelper.instance.saveAppPreference(
      key: 'theme_mode',
      value: value == ThemeMode.dark ? 'dark' : 'light',
    );
    themeMode = value;
    notifyListeners();
  }

  Future<void> setTextSize(TextSizeOption value) async {
    await DatabaseHelper.instance.saveAppPreference(
      key: 'text_size',
      value: value.name,
    );
    textSize = value;
    notifyListeners();
  }
}

class LexiFlipApp extends StatelessWidget {
  final AppSettingsController settings;
  final Future<void> startup;

  const LexiFlipApp({super.key, required this.settings, required this.startup});

  ThemeData _buildTheme(Brightness brightness) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: LexiColors.primary,
      brightness: brightness,
      primary: LexiColors.primary,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: brightness == Brightness.light
          ? LexiColors.background
          : colorScheme.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: brightness == Brightness.light
            ? LexiColors.background
            : colorScheme.surface,
        foregroundColor: LexiColors.darkText,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: const TextStyle(
          color: LexiColors.darkText,
          fontSize: 20,
          fontWeight: FontWeight.w800,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        hintStyle: const TextStyle(color: LexiColors.secondaryText),
        labelStyle: const TextStyle(color: LexiColors.secondaryText),
        prefixIconColor: LexiColors.primary,
        suffixIconColor: LexiColors.secondaryText,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Color(0xFFDDE9F5)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: Color(0xFFDDE9F5)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: LexiColors.primary, width: 1.5),
        ),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: const BorderSide(color: Color(0xFFE3EFFB)),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: LexiColors.primary,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, 52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: LexiColors.primary,
          minimumSize: const Size(0, 52),
          side: const BorderSide(color: Color(0xFFC9DFF4)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 72,
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        indicatorColor: LexiColors.softBlue,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 22,
            color: states.contains(WidgetState.selected)
                ? LexiColors.primary
                : LexiColors.secondaryText,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontSize: 12,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
            color: states.contains(WidgetState.selected)
                ? LexiColors.primary
                : LexiColors.secondaryText,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: settings,
      builder: (context, _) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'LexiFlip',
        theme: _buildTheme(Brightness.light),
        darkTheme: _buildTheme(Brightness.dark),
        themeMode: settings.themeMode,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(settings.textScale)),
          child: child!,
        ),
        home: FutureBuilder<void>(
          future: startup,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const Scaffold(
                body: SafeArea(
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 16),
                        Text('LexiFlip sedang disiapkan...'),
                      ],
                    ),
                  ),
                ),
              );
            }

            if (snapshot.hasError) {
              return StartupErrorPage(settings: settings);
            }

            return StartPage(settings: settings);
          },
        ),
      ),
    );
  }
}

class StartupErrorPage extends StatefulWidget {
  final AppSettingsController settings;

  const StartupErrorPage({super.key, required this.settings});

  @override
  State<StartupErrorPage> createState() => _StartupErrorPageState();
}

class _StartupErrorPageState extends State<StartupErrorPage> {
  bool retrying = false;

  Future<void> retryInitialization() async {
    setState(() => retrying = true);

    try {
      await DatabaseHelper.instance.initDatabase();
      await widget.settings.load();

      if (!mounted) return;

      unawaited(
        Navigator.pushReplacement<void, void>(
          context,
          MaterialPageRoute<void>(
            builder: (_) => StartPage(settings: widget.settings),
          ),
        ),
      );
    } catch (error, stackTrace) {
      _logDatabaseError(
        'Gagal mengulangi inisialisasi database atau pengaturan',
        error,
        stackTrace,
      );
      if (!mounted) return;
    } finally {
      if (mounted) setState(() => retrying = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.error_outline,
                  size: 56,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(height: 16),
                const Text(
                  'LexiFlip belum dapat dimulai.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Database atau pengaturan aplikasi gagal dimuat. '
                  'Periksa penyimpanan perangkat, lalu coba lagi.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: retrying ? null : retryInitialization,
                  child: retrying
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Coba lagi'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class SettingsPage extends StatelessWidget {
  final AppSettingsController settings;

  const SettingsPage({super.key, required this.settings});

  Future<void> _changeTheme(BuildContext context, ThemeMode mode) async {
    try {
      await settings.setThemeMode(mode);
    } catch (error, stackTrace) {
      _logDatabaseError('Gagal menyimpan tema', error, stackTrace);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Gagal menyimpan tema.')));
    }
  }

  Future<void> _changeTextSize(
    BuildContext context,
    TextSizeOption size,
  ) async {
    try {
      await settings.setTextSize(size);
    } catch (error, stackTrace) {
      _logDatabaseError('Gagal menyimpan ukuran teks', error, stackTrace);
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Gagal menyimpan ukuran teks.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: settings,
      builder: (context, _) => Scaffold(
        appBar: AppBar(title: const Text('Pengaturan')),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('Tampilan', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Tema',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 12),
                    SegmentedButton<ThemeMode>(
                      segments: const [
                        ButtonSegment(
                          value: ThemeMode.light,
                          label: Text('Terang'),
                          icon: Icon(Icons.light_mode_outlined),
                        ),
                        ButtonSegment(
                          value: ThemeMode.dark,
                          label: Text('Gelap'),
                          icon: Icon(Icons.dark_mode_outlined),
                        ),
                      ],
                      selected: {settings.themeMode},
                      onSelectionChanged: (selection) {
                        _changeTheme(context, selection.first);
                      },
                    ),
                    const SizedBox(height: 24),
                    Text(
                      'Ukuran teks',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 12),
                    SegmentedButton<TextSizeOption>(
                      segments: const [
                        ButtonSegment(
                          value: TextSizeOption.small,
                          label: Text('Kecil'),
                        ),
                        ButtonSegment(
                          value: TextSizeOption.medium,
                          label: Text('Sedang'),
                        ),
                        ButtonSegment(
                          value: TextSizeOption.large,
                          label: Text('Besar'),
                        ),
                      ],
                      selected: {settings.textSize},
                      onSelectionChanged: (selection) {
                        _changeTextSize(context, selection.first);
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Card(
              child: ListTile(
                leading: const Icon(Icons.info_outline),
                title: const Text('Tentang Aplikasi'),
                subtitle: const Text('Informasi mengenai LexiFlip'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Navigator.push<void>(
                    context,
                    MaterialPageRoute<void>(builder: (_) => const AboutPage()),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// HALAMAN AWAL: DAFTAR ATAU LOGIN
// ============================================================

class StartPage extends StatefulWidget {
  final AppSettingsController settings;

  const StartPage({super.key, required this.settings});

  @override
  State<StartPage> createState() => _StartPageState();
}

class _StartPageState extends State<StartPage> {
  late final Future<Map<String, Object?>?> _loginSession =
      _withDatabaseErrorLogging(
        'Gagal membaca sesi login',
        DatabaseHelper.instance.cekSesiLogin,
      );

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, Object?>?>(
      future: _loginSession,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        if (snapshot.hasError) {
          return Scaffold(
            body: Center(
              child: Text(
                'Sesi pengguna tidak dapat dimuat. '
                'Periksa penyimpanan aplikasi dan coba lagi.',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }

        final akun = snapshot.data;

        if (akun != null) {
          return DashboardPage(
            nama: akun['nama'] as String? ?? '',
            settings: widget.settings,
          );
        }

        return WelcomePage(settings: widget.settings);
      },
    );
  }
}

class WelcomePage extends StatelessWidget {
  final AppSettingsController? settings;

  const WelcomePage({super.key, this.settings});

  @override
  Widget build(BuildContext context) {
    final appSettings = settings ?? AppSettingsController();

    return Scaffold(
      backgroundColor: LexiColors.background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
          child: Column(
            children: [
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  tooltip: 'Pengaturan',
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: LexiColors.darkText,
                  ),
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => SettingsPage(settings: appSettings),
                      ),
                    );
                  },
                  icon: const Icon(Icons.settings_outlined),
                ),
              ),
              const SizedBox(height: 28),
              Container(
                width: 112,
                height: 112,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [LexiColors.primary, Color(0xFF70B5F5)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(32),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x29347FE0),
                      blurRadius: 24,
                      offset: Offset(0, 10),
                    ),
                  ],
                ),
                child: const Icon(
                  Icons.menu_book_rounded,
                  size: 56,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 24),
              const Text(
                'LexiFlip',
                style: TextStyle(
                  color: LexiColors.darkText,
                  fontSize: 38,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -1,
                ),
              ),
              const SizedBox(height: 10),
              const Text(
                'Belajar Coding Jadi Lebih Mudah!',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: LexiColors.darkText,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Belajar dasar C++ lewat materi, flashcard, dan latihan yang mudah dipahami.',
                textAlign: TextAlign.center,
                style: TextStyle(color: LexiColors.secondaryText, height: 1.5),
              ),
              const SizedBox(height: 38),
              LexiCard(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    SizedBox(
                      width: double.infinity,
                      child: Container(
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [LexiColors.primary, Color(0xFF70B5F5)],
                          ),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.transparent,
                            shadowColor: Colors.transparent,
                          ),
                          onPressed: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    DaftarAkunPage(settings: appSettings),
                              ),
                            );
                          },
                          icon: const Icon(Icons.person_add_alt_1),
                          label: const Text('DAFTAR AKUN'),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => LoginPage(settings: appSettings),
                            ),
                          );
                        },
                        icon: const Icon(Icons.login),
                        label: const Text('LOGIN'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================
// HALAMAN DAFTAR AKUN
// ============================================================

class DaftarAkunPage extends StatefulWidget {
  final AppSettingsController settings;

  const DaftarAkunPage({super.key, required this.settings});

  @override
  State<DaftarAkunPage> createState() => _DaftarAkunPageState();
}

class _DaftarAkunPageState extends State<DaftarAkunPage> {
  final namaController = TextEditingController();
  final usernameController = TextEditingController();
  final passwordController = TextEditingController();
  final konfirmasiController = TextEditingController();

  bool loading = false;
  bool sembunyikanPassword = true;

  @override
  void dispose() {
    namaController.dispose();
    usernameController.dispose();
    passwordController.dispose();
    konfirmasiController.dispose();
    super.dispose();
  }

  Future<void> daftar() async {
    final nama = namaController.text.trim();
    final username = usernameController.text.trim();
    final password = passwordController.text;
    final konfirmasi = konfirmasiController.text;

    if (nama.isEmpty || username.isEmpty || password.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Semua kolom wajib diisi.')));
      return;
    }

    if (password.length < 6) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Kata sandi minimal 6 karakter.')),
      );
      return;
    }

    if (password != konfirmasi) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Konfirmasi kata sandi tidak sama.')),
      );
      return;
    }

    setState(() => loading = true);

    try {
      await DatabaseHelper.instance.daftarAkun(
        nama: nama,
        username: username,
        password: password,
      );

      if (!mounted) return;

      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(
          builder: (_) => DashboardPage(nama: nama, settings: widget.settings),
        ),
        (route) => false,
      );
    } catch (error, stackTrace) {
      _logDatabaseError('Gagal membuat akun', error, stackTrace);
      if (!mounted) return;

      final message =
          error.toString().contains('Nama pengguna sudah digunakan.')
          ? 'Nama pengguna sudah digunakan.'
          : 'Akun tidak dapat dibuat. Coba lagi.';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Daftar Akun'),
        backgroundColor: LexiColors.background,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: [
          const LexiPageHeader(
            title: 'Buat akun LexiFlip',
            subtitle: 'Siap belajar C++ bersama LexiFlip',
            trailing: Icon(
              Icons.person_add_alt_1,
              color: Colors.white,
              size: 30,
            ),
          ),
          const SizedBox(height: 20),
          LexiCard(
            child: Column(
              children: [
                TextField(
                  controller: namaController,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Nama lengkap',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: usernameController,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Nama pengguna',
                    prefixIcon: Icon(Icons.account_circle_outlined),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: passwordController,
                  obscureText: sembunyikanPassword,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: 'Kata sandi',
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      onPressed: () => setState(
                        () => sembunyikanPassword = !sembunyikanPassword,
                      ),
                      icon: Icon(
                        sembunyikanPassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: konfirmasiController,
                  obscureText: true,
                  onSubmitted: (_) => loading ? null : daftar(),
                  decoration: const InputDecoration(
                    labelText: 'Konfirmasi kata sandi',
                    prefixIcon: Icon(Icons.lock_outline),
                  ),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [LexiColors.primary, Color(0xFF70B5F5)],
                      ),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        shadowColor: Colors.transparent,
                      ),
                      onPressed: loading ? null : daftar,
                      child: loading
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text('Buat Akun'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// HALAMAN LOGIN
// ============================================================

class LoginPage extends StatefulWidget {
  final AppSettingsController settings;

  const LoginPage({super.key, required this.settings});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final usernameController = TextEditingController();
  final passwordController = TextEditingController();

  bool loading = false;
  bool sembunyikanPassword = true;

  @override
  void dispose() {
    usernameController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  Future<void> login() async {
    final username = usernameController.text.trim();
    final password = passwordController.text;

    if (username.isEmpty || password.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Masukkan nama pengguna dan kata sandi.')),
      );
      return;
    }

    setState(() => loading = true);

    try {
      final akun = await DatabaseHelper.instance.loginAkun(
        username: username,
        password: password,
      );

      if (!mounted) return;

      if (akun == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Nama pengguna atau kata sandi salah.')),
        );
        return;
      }

      final nama = akun['nama'] as String? ?? '';

      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(
          builder: (_) => DashboardPage(nama: nama, settings: widget.settings),
        ),
        (route) => false,
      );
    } catch (error, stackTrace) {
      _logDatabaseError('Gagal login', error, stackTrace);
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Login tidak dapat diproses.')),
      );
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Masuk'),
        backgroundColor: LexiColors.background,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: [
          LexiPageHeader(
            title: 'Selamat datang kembali',
            subtitle: 'Lanjutkan perjalanan belajarmu',
            trailing: const Icon(Icons.login, color: Colors.white, size: 30),
          ),
          const SizedBox(height: 20),
          LexiCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: usernameController,
                  autocorrect: false,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Nama pengguna',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: passwordController,
                  obscureText: sembunyikanPassword,
                  onSubmitted: (_) => loading ? null : login(),
                  decoration: InputDecoration(
                    labelText: 'Kata sandi',
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      onPressed: () => setState(
                        () => sembunyikanPassword = !sembunyikanPassword,
                      ),
                      icon: Icon(
                        sembunyikanPassword
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [LexiColors.primary, Color(0xFF70B5F5)],
                      ),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.transparent,
                        shadowColor: Colors.transparent,
                      ),
                      onPressed: loading ? null : login,
                      child: loading
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text('Masuk'),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
// ============================================================
// DASHBOARD
// ============================================================

class DashboardPage extends StatefulWidget {
  final String nama;
  final AppSettingsController settings;

  const DashboardPage({super.key, required this.nama, required this.settings});

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  int halaman = 0;
  late String nama;

  @override
  void initState() {
    super.initState();
    nama = widget.nama;
  }

  Future<void> keluar() async {
    final konfirmasi = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Konfirmasi Keluar'),
        content: const Text(
          'Apakah kamu yakin ingin keluar dan kembali ke halaman masuk?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Keluar'),
          ),
        ],
      ),
    );

    if (konfirmasi != true || !mounted) return;

    // Hapus sesi, tetapi akun dan progres tidak dihapus.
    try {
      await DatabaseHelper.instance.logout();
    } catch (error, stackTrace) {
      _logDatabaseError('Gagal keluar dari akun', error, stackTrace);
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Gagal keluar dari akun.')));
      return;
    }

    if (!mounted) return;

    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => StartPage(settings: widget.settings)),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      DashboardHome(
        nama: nama,
        onOpen: (index) {
          setState(() {
            halaman = index;
          });
        },
        onOpenProfile: () async {
          final hasil = await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const ProfilePage()),
          );

          if (hasil is String && hasil.trim().isNotEmpty) {
            setState(() {
              nama = hasil.trim();
            });
          }
        },
      ),
      const ChapterPage(mode: 'materi'),
      const ChapterPage(mode: 'flashcard'),
      const ChapterPage(mode: 'latihan'),
      const ProgressPage(),
    ];

    return Scaffold(
      body: IndexedStack(index: halaman, children: pages),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(
              color: Color(0x140F3F67),
              blurRadius: 20,
              offset: Offset(0, -6),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: NavigationBar(
            selectedIndex: halaman,
            onDestinationSelected: (index) {
              setState(() {
                halaman = index;
              });
            },
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.home_outlined),
                selectedIcon: Icon(Icons.home_rounded),
                label: 'Beranda',
              ),
              NavigationDestination(
                icon: Icon(Icons.menu_book_outlined),
                selectedIcon: Icon(Icons.menu_book_rounded),
                label: 'Materi',
              ),
              NavigationDestination(
                icon: Icon(Icons.style_outlined),
                selectedIcon: Icon(Icons.style_rounded),
                label: 'Flashcard',
              ),
              NavigationDestination(
                icon: Icon(Icons.code_outlined),
                selectedIcon: Icon(Icons.code_rounded),
                label: 'Latihan',
              ),
              NavigationDestination(
                icon: Icon(Icons.insights_outlined),
                selectedIcon: Icon(Icons.insights_rounded),
                label: 'Progress',
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================
// DASHBOARD HOME
// ============================================================

class DashboardHome extends StatelessWidget {
  final String nama;
  final ValueChanged<int> onOpen;
  final VoidCallback onOpenProfile;

  const DashboardHome({
    super.key,
    required this.nama,
    required this.onOpen,
    required this.onOpenProfile,
  });

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: LexiPageHeader(
            title: 'Halo, ${nama.isEmpty ? 'Pelajar' : nama}',
            subtitle: 'Selamat belajar C++ hari ini!',
            trailing: GestureDetector(
              onTap: onOpenProfile,
              child: const CircleAvatar(
                radius: 24,
                backgroundColor: Colors.white,
                child: Icon(Icons.person_outline, color: LexiColors.primary),
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 0),
          sliver: SliverToBoxAdapter(
            child: LexiCard(
              padding: const EdgeInsets.all(16),
              color: const Color(0xFFF0F7FF),
              child: const Row(
                children: [
                  CircleAvatar(
                    radius: 24,
                    backgroundColor: LexiColors.primary,
                    foregroundColor: Colors.white,
                    child: Icon(Icons.bolt_rounded),
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Rangkuman Belajar',
                          style: TextStyle(
                            color: LexiColors.darkText,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        SizedBox(height: 3),
                        Text(
                          'Lanjutkan materi untuk mengembangkan kemampuanmu.',
                          style: TextStyle(
                            color: LexiColors.secondaryText,
                            height: 1.35,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(18, 20, 18, 8),
          sliver: const SliverToBoxAdapter(
            child: Text(
              'Menu Belajar',
              style: TextStyle(
                color: LexiColors.darkText,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          sliver: SliverGrid(
            delegate: SliverChildListDelegate([
              _dashboardMenu(context, 'Materi', Icons.menu_book_rounded, 1),
              _dashboardMenu(context, 'Flashcard', Icons.style_rounded, 2),
              _dashboardMenu(context, 'Latihan', Icons.code_rounded, 3),
              _dashboardMenu(context, 'Progress', Icons.insights_rounded, 4),
            ]),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 12,
              crossAxisSpacing: 12,
              childAspectRatio: 1.55,
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(18, 22, 18, 8),
          sliver: const SliverToBoxAdapter(
            child: Text(
              'Daftar Bab',
              style: TextStyle(
                color: LexiColors.darkText,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
          sliver: SliverToBoxAdapter(
            child: FutureBuilder<List<Map<String, Object?>>>(
              future: _withDatabaseErrorLogging(
                'Gagal memuat bab di dashboard',
                () => DatabaseHelper.instance.database.query(
                  'bab',
                  orderBy: 'urutan ASC',
                ),
              ),
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Padding(
                    padding: EdgeInsets.all(20),
                    child: Center(child: CircularProgressIndicator()),
                  );
                }

                if (snapshot.hasError) {
                  return _MessageCard(
                    message: 'Bab tidak dapat dimuat. Coba buka kembali halaman ini.',
                  );
                }

                final data = snapshot.data ?? [];

                if (data.isEmpty) {
                  return const _MessageCard(message: 'Belum ada data bab.');
                }

                return Column(
                  children: data.map((bab) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: LexiCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => ChapterDetailPage(bab: bab),
                            ),
                          );
                        },
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 22,
                              backgroundColor: LexiColors.softBlue,
                              foregroundColor: LexiColors.primary,
                              child: Text(
                                '${bab['urutan']}',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${bab['judul']}',
                                    style: const TextStyle(
                                      color: LexiColors.darkText,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '${bab['deskripsi']}',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: LexiColors.secondaryText,
                                      height: 1.35,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const Icon(
                              Icons.chevron_right,
                              color: LexiColors.secondaryText,
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _dashboardMenu(
    BuildContext context,
    String title,
    IconData icon,
    int index,
  ) {
    return LexiCard(
      padding: const EdgeInsets.all(14),
      onTap: () => onOpen(index),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: LexiColors.softBlue,
            foregroundColor: LexiColors.primary,
            child: Icon(icon, size: 21),
          ),
          const SizedBox(height: 8),
          Text(
            title,
            style: const TextStyle(
              color: LexiColors.darkText,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// CHAPTER PAGE
// ============================================================

class ChapterPage extends StatelessWidget {
  final String mode;

  const ChapterPage({super.key, required this.mode});

  @override
  Widget build(BuildContext context) {
    String title;

    if (mode == 'materi') {
      title = 'Pilih Bab Materi';
    } else if (mode == 'flashcard') {
      title = 'Pilih Bab Flashcard';
    } else {
      title = 'Pilih Bab Latihan';
    }

    return FutureBuilder<List<Map<String, Object?>>>(
      future: _withDatabaseErrorLogging(
        'Gagal memuat daftar bab',
        () => DatabaseHelper.instance.database.query(
          'bab',
          orderBy: 'urutan ASC',
        ),
      ),
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }

        if (snapshot.hasError) {
          return Center(
            child: Text(
              'Daftar bab tidak dapat dimuat. Coba buka kembali halaman ini.',
              textAlign: TextAlign.center,
            ),
          );
        }

        final data = snapshot.data ?? [];

        if (data.isEmpty) {
          return const Center(child: Text('Belum ada data bab.'));
        }

        final icon = mode == 'materi'
            ? Icons.menu_book_rounded
            : mode == 'flashcard'
            ? Icons.style_rounded
            : Icons.code_rounded;

        return Column(
          children: [
            LexiPageHeader(
              title: title,
              subtitle: 'Pilih bab yang ingin dipelajari',
              trailing: Icon(icon, color: Colors.white, size: 32),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
                children: data.map((bab) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: LexiCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 16,
                      ),
                      onTap: () {
                        Widget page;

                        if (mode == 'materi') {
                          page = MateriPage(bab: bab);
                        } else if (mode == 'flashcard') {
                          page = FlashcardPage(bab: bab);
                        } else {
                          page = LatihanPage(bab: bab);
                        }

                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => page),
                        );
                      },
                      child: Row(
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: LexiColors.softBlue,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            alignment: Alignment.center,
                            child: Text(
                              '${bab['urutan']}',
                              style: const TextStyle(
                                color: LexiColors.primary,
                                fontWeight: FontWeight.w800,
                                fontSize: 18,
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${bab['judul']}',
                                  style: const TextStyle(
                                    color: LexiColors.darkText,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 16,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${bab['deskripsi']}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    color: LexiColors.secondaryText,
                                    height: 1.35,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          const Icon(
                            Icons.chevron_right_rounded,
                            color: LexiColors.secondaryText,
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
        );
      },
    );
  }
}

// ============================================================
// DETAIL BAB
// ============================================================

class ChapterDetailPage extends StatelessWidget {
  final Map<String, Object?> bab;

  const ChapterDetailPage({super.key, required this.bab});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('${bab['judul']}')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Text('${bab['deskripsi']}', style: const TextStyle(fontSize: 17)),
          const SizedBox(height: 25),
          FilledButton.icon(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => MateriPage(bab: bab)),
              );
            },
            icon: const Icon(Icons.menu_book),
            label: const Text('Belajar Materi'),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => FlashcardPage(bab: bab)),
              );
            },
            icon: const Icon(Icons.style),
            label: const Text('Mulai Flashcard'),
          ),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => LatihanPage(bab: bab)),
              );
            },
            icon: const Icon(Icons.code),
            label: const Text('Kerjakan Latihan'),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// MATERI
// ============================================================

class MateriPage extends StatefulWidget {
  final Map<String, Object?> bab;

  const MateriPage({super.key, required this.bab});

  @override
  State<MateriPage> createState() => _MateriPageState();
}

class _MateriPageState extends State<MateriPage> {
  late final Future<_MateriPageData> _futureMateri = _withDatabaseErrorLogging(
    'Gagal memuat materi',
    _muatMateri,
  );
  final TextEditingController _searchController = TextEditingController();
  final Set<int> _baruDitandaiSelesai = {};

  Future<_MateriPageData> _muatMateri() async {
    final data = await DatabaseHelper.instance.database.query(
      'materi',
      where: 'bab_id = ?',
      whereArgs: [widget.bab['id']],
    );
    final ids = data.map((materi) => materi['id']).whereType<int>().toList();
    final selesaiIds = await DatabaseHelper.instance.getMateriSelesaiIds(
      materiIds: ids,
    );
    return _MateriPageData(materi: data, selesaiIds: selesaiIds);
  }

  Future<bool> _tandaiSelesai(int materiId) async {
    try {
      await DatabaseHelper.instance.tandaiMateriSelesai(materiId: materiId);
      if (!mounted) return false;
      setState(() => _baruDitandaiSelesai.add(materiId));
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Materi ditandai selesai.')));
      return true;
    } catch (error, stackTrace) {
      _logDatabaseError('Gagal menyimpan progres materi', error, stackTrace);
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Gagal menyimpan progres materi.')),
      );
      return false;
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchController.text.trim().toLowerCase();

    return Scaffold(
      appBar: AppBar(title: Text('${widget.bab['judul']}')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 0),
            child: TextField(
              controller: _searchController,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Cari materi C++...',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Hapus pencarian',
                        onPressed: () {
                          _searchController.clear();
                          setState(() {});
                        },
                        icon: const Icon(Icons.close),
                      ),
                border: const OutlineInputBorder(),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: FutureBuilder<_MateriPageData>(
              future: _futureMateri,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }

                if (snapshot.hasError) {
                  return const Center(
                    child: Text(
                      'Materi tidak dapat dimuat. Coba buka kembali halaman ini.',
                      textAlign: TextAlign.center,
                    ),
                  );
                }

                final data = snapshot.data?.materi ?? [];
                final selesaiIds = <int>{
                  ...?snapshot.data?.selesaiIds,
                  ..._baruDitandaiSelesai,
                };
                final materiTampil = query.isEmpty
                    ? data
                    : data.where((materi) {
                        final judul = '${materi['judul']}'.toLowerCase();
                        final isi = '${materi['isi']}'.toLowerCase();
                        return judul.contains(query) || isi.contains(query);
                      }).toList();

                return ListView(
                  padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                  children: [
                    if (materiTampil.isEmpty)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Text(
                            query.isEmpty
                                ? 'Belum ada materi pada bab ini.'
                                : 'Materi tidak ditemukan',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    else if (query.isNotEmpty)
                      ...materiTampil.map((materi) {
                        final id = materi['id'];
                        return Card(
                          margin: const EdgeInsets.only(bottom: 10),
                          child: ListTile(
                            title: Text('${materi['judul']}'),
                            subtitle: Text(
                              '${materi['isi']}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: id is int
                                ? () {
                                    Navigator.push(
                                      context,
                                      MaterialPageRoute<void>(
                                        builder: (_) => MateriDetailPage(
                                          materi: materi,
                                          isCompleted: selesaiIds.contains(id),
                                          onMarkComplete: _tandaiSelesai,
                                        ),
                                      ),
                                    );
                                  }
                                : null,
                          ),
                        );
                      })
                    else
                      ...materiTampil.map((materi) {
                        final id = materi['id'];
                        return _MateriContentCard(
                          materi: materi,
                          isCompleted: selesaiIds.contains(id),
                          onMarkComplete: id is int && !selesaiIds.contains(id)
                              ? () async {
                                  await _tandaiSelesai(id);
                                }
                              : null,
                        );
                      }),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _MateriPageData {
  final List<Map<String, Object?>> materi;
  final Set<int> selesaiIds;

  const _MateriPageData({required this.materi, required this.selesaiIds});
}

class MateriDetailPage extends StatefulWidget {
  final Map<String, Object?> materi;
  final bool isCompleted;
  final Future<bool> Function(int materiId) onMarkComplete;

  const MateriDetailPage({
    super.key,
    required this.materi,
    required this.isCompleted,
    required this.onMarkComplete,
  });

  @override
  State<MateriDetailPage> createState() => _MateriDetailPageState();
}

class _MateriDetailPageState extends State<MateriDetailPage> {
  late bool _isCompleted = widget.isCompleted;

  Future<void> _tandaiSelesai() async {
    final id = widget.materi['id'];
    if (id is! int) return;

    final berhasil = await widget.onMarkComplete(id);
    if (mounted && berhasil) {
      setState(() => _isCompleted = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('${widget.materi['judul']}')),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          _MateriContentCard(
            materi: widget.materi,
            isCompleted: _isCompleted,
            onMarkComplete: _isCompleted ? null : _tandaiSelesai,
          ),
        ],
      ),
    );
  }
}

class _MateriContentCard extends StatelessWidget {
  final Map<String, Object?> materi;
  final bool isCompleted;
  final VoidCallback? onMarkComplete;

  const _MateriContentCard({
    required this.materi,
    required this.isCompleted,
    required this.onMarkComplete,
  });

  @override
  Widget build(BuildContext context) {
    return LexiCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${materi['judul']}',
            style: const TextStyle(
              color: LexiColors.darkText,
              fontSize: 22,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '${materi['isi']}',
            style: const TextStyle(
              color: LexiColors.darkText,
              fontSize: 16,
              height: 1.55,
            ),
          ),
          const SizedBox(height: 15),
          const Text(
            'Contoh Kode:',
            style: TextStyle(
              color: LexiColors.darkText,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          CodeBox(text: '${materi['contoh']}'),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton.icon(
              onPressed: onMarkComplete,
              icon: Icon(isCompleted ? Icons.check_circle : Icons.check),
              label: Text(isCompleted ? 'Selesai' : 'Tandai selesai'),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// CODE BOX
// ============================================================

class CodeBox extends StatelessWidget {
  final String text;

  const CodeBox({super.key, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(15, 10, 8, 15),
      decoration: BoxDecoration(
        color: const Color(0xFF1F3551),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: IconButton(
              tooltip: 'Salin kode',
              visualDensity: VisualDensity.compact,
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: text));
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Kode berhasil disalin')),
                  );
                }
              },
              icon: const Icon(
                Icons.copy_rounded,
                color: Color(0xFFBFD9F7),
                size: 18,
              ),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Text(
              text,
              style: const TextStyle(
                color: Color(0xFFF3F7FC),
                fontFamily: 'monospace',
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ============================================================
// FLASHCARD
// ============================================================

class FlashcardPage extends StatefulWidget {
  final Map<String, Object?> bab;
  final bool hanyaBelumPaham;

  const FlashcardPage({
    super.key,
    required this.bab,
    this.hanyaBelumPaham = false,
  });

  @override
  State<FlashcardPage> createState() => _FlashcardPageState();
}

class _FlashcardPageState extends State<FlashcardPage> {
  List<Map<String, Object?>> cards = [];

  int index = 0;
  int jumlahPaham = 0;
  int jumlahBelumPaham = 0;
  bool dibalik = false;
  bool loading = true;

  String? errorMessage;

  @override
  void initState() {
    super.initState();
    loadCards();
  }

  Future<void> loadCards() async {
    try {
      final result = widget.hanyaBelumPaham
          ? await DatabaseHelper.instance.getFlashcardBelumPaham(
              babId: widget.bab['id'] as int,
            )
          : await DatabaseHelper.instance.database.query(
              'flashcard',
              where: 'bab_id = ?',
              whereArgs: [widget.bab['id']],
            );

      if (!mounted) return;

      setState(() {
        cards = result;
        loading = false;
      });
    } catch (error, stackTrace) {
      _logDatabaseError('Gagal memuat flashcard', error, stackTrace);
      if (!mounted) return;

      setState(() {
        loading = false;
        errorMessage =
            'Flashcard tidak dapat dimuat. Coba buka kembali halaman ini.';
      });
    }
  }

  Future<void> simpanStatus(String status) async {
    if (cards.isEmpty) return;

    final flashcardId = cards[index]['id'];

    if (flashcardId is! int) return;

    try {
      await DatabaseHelper.instance.simpanFlashcardStatus(
        flashcardId: flashcardId,
        status: status,
      );
    } catch (error, stackTrace) {
      _logDatabaseError('Gagal menyimpan status flashcard', error, stackTrace);
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Gagal menyimpan status flashcard.')),
      );
      return;
    }

    if (!mounted) return;

    if (status == 'Paham') {
      jumlahPaham++;
    } else if (status == 'Belum Paham') {
      jumlahBelumPaham++;
    }

    if (index < cards.length - 1) {
      setState(() {
        index++;
        dibalik = false;
      });
    } else {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => FlashcardSelesaiPage(
            judulBab: '${widget.bab['judul']}',
            totalKartu: cards.length,
            jumlahPaham: jumlahPaham,
            jumlahBelumPaham: jumlahBelumPaham,
            bab: widget.bab,
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (errorMessage != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Flashcard')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Text(errorMessage!, textAlign: TextAlign.center),
          ),
        ),
      );
    }

    if (cards.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Flashcard')),
        body: const Center(child: Text('Belum ada flashcard pada bab ini.')),
      );
    }

    final card = cards[index];

    return Scaffold(
      appBar: AppBar(
        title: Text('Flashcard ${index + 1}/${cards.length}'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(6),
          child: LinearProgressIndicator(
            value: (index + 1) / cards.length,
            minHeight: 4,
            backgroundColor: LexiColors.iceBlue,
            valueColor: const AlwaysStoppedAnimation(LexiColors.primary),
          ),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
        child: Column(
          children: [
            Expanded(
              child: GestureDetector(
                onTap: () {
                  setState(() {
                    dibalik = !dibalik;
                  });
                },
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 280),
                  switchInCurve: Curves.easeOutCubic,
                  transitionBuilder: (child, animation) {
                    final turn = Tween(
                      begin: 0.94,
                      end: 1.0,
                    ).animate(animation);
                    return ScaleTransition(scale: turn, child: child);
                  },
                  child: Container(
                    key: ValueKey('$index-$dibalik'),
                    width: double.infinity,
                    padding: const EdgeInsets.all(25),
                    decoration: BoxDecoration(
                      gradient: dibalik
                          ? const LinearGradient(
                              colors: [LexiColors.iceBlue, Color(0xFFE8F3FF)],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            )
                          : const LinearGradient(
                              colors: [Colors.white, LexiColors.iceBlue],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: const Color(0xFFD9E8F7)),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x1A347FE0),
                          blurRadius: 24,
                          offset: Offset(0, 10),
                        ),
                      ],
                    ),
                    child: Center(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              dibalik ? Icons.lightbulb : Icons.help_outline,
                              size: 55,
                              color: LexiColors.primary,
                            ),
                            const SizedBox(height: 20),
                            Text(
                              dibalik
                                  ? '${card['jawaban']}'
                                  : '${card['pertanyaan']}',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            if (dibalik) ...[
                              const SizedBox(height: 20),
                              CodeBox(text: '${card['contoh']}'),
                            ],
                            const SizedBox(height: 20),
                            Text(
                              dibalik
                                  ? 'Ketuk untuk kembali'
                                  : 'Ketuk kartu untuk FLIP',
                              style: TextStyle(color: LexiColors.secondaryText),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (dibalik) ...[
              const SizedBox(height: 15),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFFFF1F1),
                        foregroundColor: LexiColors.error,
                        minimumSize: const Size(0, 52),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      onPressed: () => simpanStatus('Belum Paham'),
                      icon: const Icon(Icons.close),
                      label: const Text('Belum Paham'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: LexiColors.success,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 52),
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      onPressed: () => simpanStatus('Paham'),
                      icon: const Icon(Icons.check),
                      label: const Text('Paham'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class FlashcardSelesaiPage extends StatelessWidget {
  final String judulBab;
  final int totalKartu;
  final int jumlahPaham;
  final int jumlahBelumPaham;
  final Map<String, Object?> bab;

  const FlashcardSelesaiPage({
    super.key,
    required this.judulBab,
    required this.totalKartu,
    required this.jumlahPaham,
    required this.jumlahBelumPaham,
    required this.bab,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Belajar Selesai')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.emoji_events_rounded,
                size: 90,
                color: Colors.amber,
              ),
              const SizedBox(height: 20),
              const Text(
                'Hebat! 🎉',
                style: TextStyle(fontSize: 30, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              Text(
                'Kamu telah menyelesaikan flashcard '
                'bab $judulBab.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 17),
              ),
              const SizedBox(height: 10),
              Text('Total kartu: $totalKartu'),
              const SizedBox(height: 8),
              Text('Sudah Paham: $jumlahPaham'),
              Text('Belum Paham: $jumlahBelumPaham'),
              const SizedBox(height: 25),
              if (jumlahBelumPaham > 0) ...[
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () {
                      Navigator.pushReplacement(
                        context,
                        MaterialPageRoute(
                          builder: (_) =>
                              FlashcardPage(bab: bab, hanyaBelumPaham: true),
                        ),
                      );
                    },
                    icon: const Icon(Icons.replay),
                    label: const Text('Ulangi Belum Paham'),
                  ),
                ),
                const SizedBox(height: 10),
              ],
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.arrow_back),
                  label: const Text('Kembali ke Daftar Bab'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ============================================================
// LATIHAN KODE
// ============================================================

class LatihanPage extends StatefulWidget {
  final Map<String, Object?> bab;

  const LatihanPage({super.key, required this.bab});

  @override
  State<LatihanPage> createState() => _LatihanPageState();
}

class _LatihanPageState extends State<LatihanPage> {
  List<Map<String, Object?>> latihan = [];

  int index = 0;
  bool loading = true;

  String? errorMessage;
  String hasil = '';
  bool savingResult = false;

  final TextEditingController codeController = TextEditingController();

  @override
  void initState() {
    super.initState();
    loadLatihan();
  }

  @override
  void dispose() {
    codeController.dispose();
    super.dispose();
  }

  Future<void> loadLatihan() async {
    try {
      final result = await DatabaseHelper.instance.database.query(
        'latihan_kode',
        where: 'bab_id = ?',
        whereArgs: [widget.bab['id']],
        orderBy: 'id ASC',
      );

      if (!mounted) return;

      setState(() {
        latihan = result;
        loading = false;
      });
    } catch (error, stackTrace) {
      _logDatabaseError('Gagal memuat latihan', error, stackTrace);
      if (!mounted) return;

      setState(() {
        loading = false;
        errorMessage =
            'Latihan tidak dapat dimuat. Coba buka kembali halaman ini.';
      });
    }
  }

  Future<void> runCode() async {
    if (latihan.isEmpty || savingResult) return;

    final activeIndex = index;
    final soal = latihan[activeIndex];
    final latihanId = soal['id'] as int;
    final kunci = soal['kunci']?.toString() ?? '';

    final kode = codeController.text;
    if (kode.trim().isEmpty) {
      setState(() {
        hasil = 'Editor masih kosong. Tulis kode terlebih dahulu sebelum menekan Run.';
      });
      return;
    }

    final evaluation = evaluateCppAnswer(kode, kunci);
    final benar = evaluation.isCorrect;
    final alasan = evaluation.feedback;

    final pesan = benar
        ? 'BENAR\n\n$alasan\n\n'
              'Hasil panduan: ${soal['output']}\n\n'
              'Kode diperiksa berdasarkan kunci latihan, bukan dijalankan.'
        : 'BELUM BENAR\n\nPetunjuk: $alasan';

    assert(() {
      debugPrint(
        '[LatihanCode] soal=${soal['id']} index=${activeIndex + 1}/${latihan.length} '
        'instruksi=${soal['instruksi']}',
      );
      debugPrint('[LatihanCode] input=<<<$kode>>>');
      debugPrint('[LatihanCode] kunci=<<<$kunci>>>');
      debugPrint(
        '[LatihanCode] tokenInput=${describeCppTokens(kode)} '
        'normalisasiInput=${normalisasiKode(kode)}',
      );
      debugPrint(
        '[LatihanCode] tokenKunci=${describeCppTokens(kunci)} '
        'normalisasiKunci=${normalisasiKode(kunci)}',
      );
      debugPrint(
        '[LatihanCode] hasil=${benar ? 'DITERIMA' : 'DITOLAK'} alasan=$alasan',
      );
      return true;
    }());

    setState(() {
      hasil = pesan;
      savingResult = true;
    });

    try {
      await DatabaseHelper.instance.simpanHasilLatihan(
        latihanId: latihanId,
        kode: kode,
        benar: benar,
        keterangan: pesan,
      );
    } catch (error, stackTrace) {
      _logDatabaseError('Gagal menyimpan hasil latihan', error, stackTrace);
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Gagal menyimpan hasil latihan.')),
      );

      return;
    } finally {
      if (mounted) setState(() => savingResult = false);
    }
  }

  void resetEditor() {
    setState(() {
      codeController.clear();
      hasil = '';
    });
  }

  void latihanBerikutnya() {
    if (index >= latihan.length - 1) return;

    setState(() {
      index++;
      codeController.clear();
      hasil = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    if (errorMessage != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Latihan')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Text(errorMessage!, textAlign: TextAlign.center),
          ),
        ),
      );
    }

    if (latihan.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Latihan')),
        body: const Center(child: Text('Belum ada latihan pada bab ini.')),
      );
    }

    final soal = latihan[index];

    return Scaffold(
      appBar: AppBar(
        title: Text('Latihan ${index + 1}/${latihan.length}'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(6),
          child: LinearProgressIndicator(
            value: (index + 1) / latihan.length,
            minHeight: 4,
            backgroundColor: LexiColors.iceBlue,
            valueColor: const AlwaysStoppedAnimation(LexiColors.primary),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          LexiCard(
            color: LexiColors.iceBlue,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.assignment_outlined, color: LexiColors.primary),
                    SizedBox(width: 8),
                    Text(
                      'Soal Latihan',
                      style: TextStyle(
                        color: LexiColors.darkText,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  '${soal['instruksi']}',
                  style: const TextStyle(
                    color: LexiColors.darkText,
                    fontSize: 17,
                    height: 1.45,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 15),
          const Text(
            'Contoh Kode',
            style: TextStyle(
              color: LexiColors.darkText,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          CodeBox(text: '${soal['contoh']}'),
          const SizedBox(height: 15),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            decoration: BoxDecoration(
              color: const Color(0xFF1F3551),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFF304969)),
            ),
            child: TextField(
              controller: codeController,
              maxLines: 9,
              inputFormatters: [CodeAutoIndentFormatter()],
              cursorColor: LexiColors.secondary,
              style: const TextStyle(
                fontFamily: 'monospace',
                color: Color(0xFFF3F7FC),
                height: 1.45,
              ),
              decoration: const InputDecoration(
                filled: false,
                labelText: 'Code Editor',
                labelStyle: TextStyle(color: Color(0xFFBFD9F7)),
                alignLabelWithHint: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
              ),
            ),
          ),
          const SizedBox(height: 15),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 52,
                  child: FilledButton.icon(
                    onPressed: savingResult ? null : runCode,
                    icon: const Icon(Icons.play_arrow),
                    label: const Text('Run'),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: savingResult ? null : resetEditor,
                icon: const Icon(Icons.restart_alt),
                label: const Text('Reset'),
                style: OutlinedButton.styleFrom(minimumSize: const Size(0, 52)),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const Text(
            'Hasil Pemeriksaan',
            style: TextStyle(
              color: LexiColors.darkText,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: hasil.isEmpty
                  ? LexiColors.iceBlue
                  : hasil.startsWith('BENAR\n')
                  ? const Color(0xFFEAF8F2)
                  : const Color(0xFFFFF0F0),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: hasil.isEmpty
                    ? const Color(0xFFDDE9F5)
                    : hasil.startsWith('BENAR\n')
                    ? const Color(0xFFCBEBDD)
                    : const Color(0xFFF2CCCC),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  hasil.isEmpty
                      ? Icons.play_circle_outline
                      : hasil.startsWith('BENAR\n')
                      ? Icons.check_circle_outline
                      : Icons.error_outline,
                  color: hasil.isEmpty
                      ? LexiColors.primary
                      : hasil.startsWith('BENAR\n')
                      ? LexiColors.success
                      : LexiColors.error,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    hasil.isEmpty
                        ? 'Hasil pemeriksaan akan tampil di sini.'
                        : hasil,
                    style: TextStyle(
                      height: 1.45,
                      fontWeight: FontWeight.w600,
                      color: hasil.startsWith('BELUM BENAR')
                          ? const Color(0xFFA84747)
                          : LexiColors.darkText,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (index < latihan.length - 1) ...[
            const SizedBox(height: 15),
            OutlinedButton(
              onPressed: savingResult ? null : latihanBerikutnya,
              child: const Text('Latihan Berikutnya'),
            ),
          ],
        ],
      ),
    );
  }
}

// ============================================================
// PROFIL PENGGUNA
// ============================================================

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final TextEditingController namaController = TextEditingController();
  bool loading = true;
  bool sedangMenyimpan = false;
  bool modeEdit = false;
  String? username;
  String? namaSaatIni;

  @override
  void initState() {
    super.initState();
    _muatProfil();
  }

  @override
  void dispose() {
    namaController.dispose();
    super.dispose();
  }

  Future<void> _muatProfil() async {
    try {
      final data = await DatabaseHelper.instance.getPenggunaAktif();
      if (!mounted) return;

      final nama = data?['nama'] as String? ?? '';
      final user = data?['username'] as String? ?? '-';

      setState(() {
        loading = false;
        username = user;
        namaSaatIni = nama;
        namaController.text = nama;
      });
    } catch (error, stackTrace) {
      _logDatabaseError('Gagal memuat profil', error, stackTrace);
      if (!mounted) return;

      setState(() {
        loading = false;
        username = '-';
        namaSaatIni = '';
      });

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profil tidak dapat dimuat.')),
      );
    }
  }

  Future<void> _simpanProfil() async {
    final namaBaru = namaController.text.trim();

    if (namaBaru.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nama tampilan tidak boleh kosong.')),
      );
      return;
    }

    setState(() => sedangMenyimpan = true);

    try {
      await DatabaseHelper.instance.updateNamaPengguna(nama: namaBaru);

      if (!mounted) return;

      final namaTersimpan = namaBaru;
      setState(() {
        namaSaatIni = namaTersimpan;
        modeEdit = false;
      });

      Navigator.pop(context, namaTersimpan);
    } catch (error, stackTrace) {
      _logDatabaseError('Gagal menyimpan profil', error, stackTrace);
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profil tidak dapat disimpan.')),
      );
    } finally {
      if (mounted) {
        setState(() => sedangMenyimpan = false);
      }
    }
  }

  void _batalEdit() {
    setState(() {
      modeEdit = false;
      namaController.text = namaSaatIni ?? '';
    });
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Profil')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
        children: [
          LexiPageHeader(
            title: 'Profil Pengguna',
            subtitle: 'Kelola informasi akunmu',
            trailing: const CircleAvatar(
              radius: 26,
              backgroundColor: Colors.white,
              child: Icon(Icons.person_outline, color: LexiColors.primary),
            ),
          ),
          const SizedBox(height: 18),
          LexiCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Nama tampilan',
                  style: TextStyle(
                    color: LexiColors.darkText,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 12),
                if (modeEdit)
                  TextField(
                    controller: namaController,
                    decoration: const InputDecoration(
                      hintText: 'Masukkan nama tampilan',
                    ),
                  )
                else
                  Text(
                    namaSaatIni?.isNotEmpty == true
                        ? namaSaatIni!
                        : 'Belum ada nama',
                    style: const TextStyle(
                      color: LexiColors.darkText,
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                const SizedBox(height: 22),
                const Divider(color: Color(0xFFE8EFF6)),
                const SizedBox(height: 14),
                const Text(
                  'Username',
                  style: TextStyle(
                    color: LexiColors.secondaryText,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  username ?? '-',
                  style: const TextStyle(
                    color: LexiColors.darkText,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Password tidak ditampilkan untuk keamanan.',
                  style: TextStyle(
                    color: LexiColors.secondaryText,
                    fontStyle: FontStyle.italic,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          if (!modeEdit)
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => setState(() => modeEdit = true),
                icon: const Icon(Icons.edit),
                label: const Text('Edit'),
              ),
            )
          else ...[
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: sedangMenyimpan ? null : _simpanProfil,
                    icon: const Icon(Icons.save),
                    label: Text(sedangMenyimpan ? 'Menyimpan...' : 'Simpan'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: sedangMenyimpan ? null : _batalEdit,
                    icon: const Icon(Icons.cancel),
                    label: const Text('Batal'),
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

// ============================================================
// PROGRESS & STATISTIK
// ============================================================

class ProgressPage extends StatefulWidget {
  final bool statistikSaja;

  const ProgressPage({super.key, this.statistikSaja = false});

  @override
  State<ProgressPage> createState() => _ProgressPageState();
}

class _ProgressPageState extends State<ProgressPage> {
  // Future untuk statistik
  late Future<Map<String, Object?>> _futureStatistik;

  // Future untuk riwayat latihan
  late Future<List<Map<String, Object?>>> _futureHistory;

  @override
  void initState() {
    super.initState();

    // Pertama kali halaman dibuka
    _futureStatistik = _ambilStatistikDenganLog();
    _futureHistory = _ambilRiwayatDenganLog();
    progressDataVersion.addListener(_onProgressChanged);
  }

  @override
  void dispose() {
    progressDataVersion.removeListener(_onProgressChanged);
    super.dispose();
  }

  void _onProgressChanged() {
    refreshData(showMessage: false);
  }

  Future<Map<String, Object?>> _ambilStatistikDenganLog() =>
      _withDatabaseErrorLogging(
        'Gagal memuat statistik progres',
        ambilStatistik,
      );

  Future<List<Map<String, Object?>>> _ambilRiwayatDenganLog() =>
      _withDatabaseErrorLogging('Gagal memuat riwayat progres', ambilRiwayat);

  // ============================================================
  // AMBIL STATISTIK DARI DATABASE
  // ============================================================

  Future<Map<String, Object?>> ambilStatistik() async {
    final db = DatabaseHelper.instance.database;

    final totalMateri =
        Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM materi'),
        ) ??
        0;

    final materiSelesai =
        Sqflite.firstIntValue(
          await db.rawQuery(
            '''
            SELECT COUNT(DISTINCT materi_id)
            FROM log_materi
            INNER JOIN materi ON materi.id = log_materi.materi_id
            WHERE log_materi.pengguna_id = ?
            ''',
            [DatabaseHelper.userId],
          ),
        ) ??
        0;

    // ----------------------------------------------------------
    // TOTAL FLASHCARD
    // ----------------------------------------------------------

    final totalFlashcard =
        Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM flashcard'),
        ) ??
        0;

    // ----------------------------------------------------------
    // FLASHCARD YANG SUDAH PAHAM
    // ----------------------------------------------------------

    final flashcardPaham =
        Sqflite.firstIntValue(
          await db.rawQuery(
            '''
            SELECT COUNT(*)
            FROM log_belajar AS terbaru
            INNER JOIN (
              SELECT flashcard_id, MAX(id) AS log_id
              FROM log_belajar
              WHERE pengguna_id = ?
              GROUP BY flashcard_id
            ) AS terakhir
              ON terakhir.log_id = terbaru.id
            WHERE terbaru.status = ?
            ''',
            [DatabaseHelper.userId, 'Paham'],
          ),
        ) ??
        0;

    // ----------------------------------------------------------
    // TOTAL LATIHAN
    // ----------------------------------------------------------

    final totalLatihan =
        Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM latihan_kode'),
        ) ??
        0;

    // ----------------------------------------------------------
    // LATIHAN YANG PERNAH DIKERJAKAN
    // ----------------------------------------------------------

    final latihanDikerjakan =
        Sqflite.firstIntValue(
          await db.rawQuery(
            '''
            SELECT COUNT(DISTINCT latihan_id)
            FROM hasil_latihan
            INNER JOIN latihan_kode
              ON latihan_kode.id = hasil_latihan.latihan_id
            WHERE hasil_latihan.pengguna_id = ?
            ''',
            [DatabaseHelper.userId],
          ),
        ) ??
        0;

    final latihanBenar =
        Sqflite.firstIntValue(
          await db.rawQuery(
            '''
            SELECT COUNT(DISTINCT latihan_id)
            FROM hasil_latihan
            INNER JOIN latihan_kode
              ON latihan_kode.id = hasil_latihan.latihan_id
            WHERE hasil_latihan.pengguna_id = ?
              AND hasil_latihan.status = ?
            ''',
            [DatabaseHelper.userId, 'Benar'],
          ),
        ) ??
        0;

    final latihanTerakhir = await db.query(
      'hasil_latihan',
      columns: ['status', 'tanggal'],
      where: 'pengguna_id = ?',
      whereArgs: [DatabaseHelper.userId],
      orderBy: 'id DESC',
      limit: 1,
    );

    return {
      'totalMateri': totalMateri,
      'materiSelesai': materiSelesai,
      'totalFlashcard': totalFlashcard,
      'flashcardPaham': flashcardPaham,
      'totalLatihan': totalLatihan,
      'latihanDikerjakan': latihanDikerjakan,
      'latihanBenar': latihanBenar,
      'nilaiLatihanTerakhir': latihanTerakhir.isEmpty
          ? null
          : latihanTerakhir.first['status'],
      'waktuLatihanTerakhir': latihanTerakhir.isEmpty
          ? null
          : latihanTerakhir.first['tanggal'],
    };
  }

  // ============================================================
  // AMBIL RIWAYAT LATIHAN
  // ============================================================

  Future<List<Map<String, Object?>>> ambilRiwayat() async {
    final db = DatabaseHelper.instance.database;

    return await db.rawQuery(
      '''
      SELECT
        hasil_latihan.*,
        latihan_kode.instruksi
      FROM hasil_latihan
      JOIN latihan_kode
        ON latihan_kode.id =
           hasil_latihan.latihan_id
      WHERE hasil_latihan.pengguna_id = ?
      ORDER BY hasil_latihan.tanggal DESC, hasil_latihan.id DESC
      LIMIT 10
      ''',
      [DatabaseHelper.userId],
    );
  }

  // ============================================================
  // FUNGSI REFRESH
  // ============================================================

  Future<void> refreshData({bool showMessage = true}) async {
    // Baca ulang data dari database
    final statistikBaru = _ambilStatistikDenganLog();
    final historyBaru = _ambilRiwayatDenganLog();

    // Masukkan Future baru ke halaman
    setState(() {
      _futureStatistik = statistikBaru;
      _futureHistory = historyBaru;
    });

    // Tunggu statistik selesai dibaca
    try {
      await _futureStatistik;
      await _futureHistory;
    } catch (error, stackTrace) {
      _logDatabaseError('Gagal memperbarui progress', error, stackTrace);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Gagal memperbarui progress.')),
      );
      return;
    }

    // Pastikan halaman masih aktif
    if (!mounted) return;

    if (showMessage) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Progress berhasil diperbarui'),
          duration: Duration(seconds: 1),
        ),
      );
    }
  }

  // ============================================================
  // BUILD
  // ============================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // ========================================================
      // APP BAR
      // ========================================================

      appBar: widget.statistikSaja
          ? AppBar(
              title: const Text('Statistik'),

              // Tombol refresh di AppBar
              actions: [
                IconButton(
                  tooltip: 'Refresh Progress',
                  icon: const Icon(Icons.refresh),
                  onPressed: refreshData,
                ),
              ],
            )
          : null,

      // ========================================================
      // BODY
      // ========================================================
      body: FutureBuilder<Map<String, Object?>>(
        future: _futureStatistik,

        builder: (context, snapshot) {
          // ----------------------------------------------------
          // LOADING
          // ----------------------------------------------------

          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }

          // ----------------------------------------------------
          // ERROR
          // ----------------------------------------------------

          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  'Statistik tidak dapat dimuat. Coba buka kembali halaman ini.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          // ----------------------------------------------------
          // DATA
          // ----------------------------------------------------

          final data = snapshot.data ?? <String, Object?>{};
          final totalMateri = data['totalMateri'] as int? ?? 0;
          final materiSelesai = data['materiSelesai'] as int? ?? 0;
          final totalLatihan = data['totalLatihan'] as int? ?? 0;
          final latihanDikerjakan = data['latihanDikerjakan'] as int? ?? 0;
          final nilaiTerakhir = data['nilaiLatihanTerakhir'] as String?;
          final waktuTerakhir = data['waktuLatihanTerakhir'] as String?;
          final progress = totalMateri == 0
              ? 0.0
              : (materiSelesai / totalMateri).clamp(0.0, 1.0).toDouble();

          // ----------------------------------------------------
          // REFRESH INDICATOR
          // ----------------------------------------------------

          return RefreshIndicator(
            onRefresh: refreshData,

            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),

              padding: const EdgeInsets.all(18),

              children: [
                // ==================================================
                // JUDUL + TOMBOL REFRESH
                // ==================================================

                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,

                  children: [
                    const Expanded(
                      child: Text(
                        'Progress Belajar',
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),

                    // ----------------------------------------------
                    // TOMBOL REFRESH
                    // ----------------------------------------------
                    IconButton(
                      tooltip: 'Refresh Progress',

                      icon: const Icon(Icons.refresh, size: 30),

                      onPressed: refreshData,
                    ),
                  ],
                ),

                const SizedBox(height: 20),

                // ==================================================
                // CARD PROGRESS
                // ==================================================
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),

                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,

                      children: [
                        const Text(
                          'Materi Selesai',

                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),

                        const SizedBox(height: 15),

                        // ------------------------------------------
                        // BAR PROGRESS
                        // ------------------------------------------
                        LinearProgressIndicator(value: progress, minHeight: 10),

                        const SizedBox(height: 10),

                        // ------------------------------------------
                        // PERSENTASE
                        // ------------------------------------------
                        Text('${(progress * 100).round()}% selesai'),

                        const SizedBox(height: 5),

                        // ------------------------------------------
                        // JUMLAH SELESAI
                        // ------------------------------------------
                        Text(
                          '$materiSelesai dari $totalMateri materi',

                          style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 10),

                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Latihan',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '$latihanDikerjakan dari $totalLatihan latihan pernah dikerjakan',
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Nilai latihan terakhir: '
                          '${nilaiTerakhir ?? 'Belum ada nilai'}',
                        ),
                        if (waktuTerakhir != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Waktu: ${formatTanggal(waktuTerakhir)}',
                            style: TextStyle(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 10),

                // ==================================================
                // STATISTIK KARTU DAN LATIHAN
                // ==================================================
                Row(
                  children: [
                    // ----------------------------------------------
                    // KARTU PAHAM
                    // ----------------------------------------------

                    Expanded(
                      child: _statCard(
                        '${data['flashcardPaham'] ?? 0}',
                        'Kartu Paham',
                        Icons.style,
                      ),
                    ),

                    // ----------------------------------------------
                    // LATIHAN BENAR
                    // ----------------------------------------------
                    Expanded(
                      child: _statCard(
                        '${data['latihanBenar'] ?? 0}',
                        'Latihan Benar',
                        Icons.check_circle,
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 20),

                // ==================================================
                // RIWAYAT LATIHAN
                // ==================================================
                const Text(
                  'Riwayat Latihan',

                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),

                const SizedBox(height: 10),

                // ==================================================
                // FUTURE BUILDER RIWAYAT
                // ==================================================
                FutureBuilder<List<Map<String, Object?>>>(
                  future: _futureHistory,

                  builder: (context, snapshot) {
                    // ------------------------------------------------
                    // LOADING
                    // ------------------------------------------------

                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Center(child: CircularProgressIndicator());
                    }

                    // ------------------------------------------------
                    // ERROR
                    // ------------------------------------------------

                    if (snapshot.hasError) {
                      return _MessageCard(
                        message: 'Riwayat tidak dapat dimuat. Coba buka kembali halaman ini.',
                      );
                    }

                    // ------------------------------------------------
                    // DATA
                    // ------------------------------------------------

                    final history = snapshot.data ?? [];

                    // ------------------------------------------------
                    // BELUM ADA RIWAYAT
                    // ------------------------------------------------

                    if (history.isEmpty) {
                      return const _MessageCard(
                        message: 'Belum ada riwayat latihan.',
                      );
                    }

                    // ------------------------------------------------
                    // TAMPILKAN RIWAYAT
                    // ------------------------------------------------

                    return Column(
                      children: history.map((data) {
                        final benar = data['status'] == 'Benar';

                        return Card(
                          child: ListTile(
                            // ----------------------------------------
                            // ICON STATUS
                            // ----------------------------------------

                            leading: Icon(
                              benar ? Icons.check_circle : Icons.error,

                              color: benar
                                  ? Theme.of(context).colorScheme.tertiary
                                  : Theme.of(context).colorScheme.error,
                            ),

                            // ----------------------------------------
                            // STATUS
                            // ----------------------------------------
                            title: Text('${data['status']}'),

                            // ----------------------------------------
                            // INSTRUKSI
                            // ----------------------------------------
                            subtitle: Text(
                              '${data['instruksi']}\n'
                              '${formatTanggal(data['tanggal'])}',
                            ),
                            isThreeLine: true,
                          ),
                        );
                      }).toList(),
                    );
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // ============================================================
  // STAT CARD
  // ============================================================

  Widget _statCard(String angka, String judul, IconData icon) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),

        child: Column(
          children: [
            // ----------------------------------------------------
            // ICON
            // ----------------------------------------------------

            Icon(icon, size: 35, color: Theme.of(context).colorScheme.primary),

            const SizedBox(height: 5),

            // ----------------------------------------------------
            // ANGKA
            // ----------------------------------------------------
            Text(
              angka,

              style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
            ),

            // ----------------------------------------------------
            // JUDUL
            // ----------------------------------------------------
            Text(judul, textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }

  String formatTanggal(Object? value) {
    if (value is! String) return 'Waktu tidak tersedia';
    final tanggal = DateTime.tryParse(value)?.toLocal();
    if (tanggal == null) return value;

    String duaDigit(int angka) => angka.toString().padLeft(2, '0');

    return '${duaDigit(tanggal.day)}/${duaDigit(tanggal.month)}/'
        '${tanggal.year} ${duaDigit(tanggal.hour)}:${duaDigit(tanggal.minute)}';
  }
}

// ============================================================
// MESSAGE CARD
// ============================================================

class _MessageCard extends StatelessWidget {
  final String message;

  const _MessageCard({required this.message});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(padding: const EdgeInsets.all(18), child: Text(message)),
    );
  }
}
