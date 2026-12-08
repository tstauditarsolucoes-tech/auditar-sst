// Synthetic fixture for actual original renderer; never shipped.
class Company {
 final String id,name;
 final String? cnpj,city,uf,logoPath;
 const Company(this.id,this.name,{this.cnpj,this.city,this.uf,this.logoPath});
}
class WorkSite {final String? address;const WorkSite(this.address);}
class SstRecord {
 final String id,title,priority;
 final DateTime date;
 final Map<String,dynamic> payload;
 SstRecord(this.id,this.title,this.priority,this.date,this.payload);
}
