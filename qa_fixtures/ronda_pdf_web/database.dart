import 'models.dart';
class AppDatabase {
 static final instance=AppDatabase();
 Future<List<Company>> getCompanies({required bool onlyActive})async=>[];
 Future<List<WorkSite>> getWorkSites(String id,{required bool onlyActive})async=>[];
}
