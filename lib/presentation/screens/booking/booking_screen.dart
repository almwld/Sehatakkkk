import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:sehatak/core/localization/app_strings.dart';
import 'package:sehatak/core/constants/app_colors.dart';
import 'package:sehatak/core/services/toast_service.dart';

class BookingScreen extends StatefulWidget {
  final String? doctorId;
  const BookingScreen({super.key, this.doctorId});
  @override State<BookingScreen> createState() => _BookingScreenState();
}

class _BookingScreenState extends State<BookingScreen> {
  String _t(String value) => AppStrings.of(context).translate(value);
  final _functions = FirebaseFunctions.instanceFor(region: 'us-central1');
  bool _loading = true, _saving = false;
  DateTime _date = DateTime.now();
  String _time = '10:00';
  String _doctorName = '', _specialty = '';
  double _fee = 0;
  String? _error;
  Map<String,dynamic> _doctorData = {};
  List<String> _availableTimes = [];
  final _times = const ['09:00','09:30','10:00','10:30','11:00','11:30','12:00','12:30','13:00','13:30','14:00','14:30','15:00','15:30','16:00','16:30','17:00','17:30','18:00','18:30','19:00','19:30','20:00'];

  @override void initState() { super.initState(); _loadDoctor(); }
  Future<void> _loadDoctor() async {
    final id = widget.doctorId?.trim();
    if (id == null || id.isEmpty) { setState(() { _loading = false; _error = 'لم يتم تحديد الطبيب'; }); return; }
    try {
      final snap = await FirebaseFirestore.instance.collection('doctors').doc(id).get();
      if (!snap.exists) throw Exception(_t('الطبيب غير موجود'));
      final d = snap.data()!;
      if (!mounted) return;
      setState(() { _doctorData=d; _doctorName=d['name']?.toString()??''; _specialty=d['specialty']?.toString()??''; _fee=double.tryParse((d['consultationFee']??d['fee']??0).toString())??0; _loading=false; }); await _refreshAvailability();
    } catch (_) { if (mounted) setState(() { _loading = false; _error = _t('تعذر تحميل بيانات الطبيب'); }); }
  }

  String _dayName(DateTime d)=>_t(const {6:'السبت',7:'الأحد',1:'الاثنين',2:'الثلاثاء',3:'الأربعاء',4:'الخميس',5:'الجمعة'}[d.weekday]??'');
  bool _isVacation(DateTime d){final v=_doctorData['vacations'];if(v is! List)return false;for(final x in v){if(x is Map){final a=DateTime.tryParse(x['start']?.toString()??'');final b=DateTime.tryParse(x['end']?.toString()??'');if(a!=null&&b!=null&&!d.isBefore(DateTime(a.year,a.month,a.day))&&!d.isAfter(DateTime(b.year,b.month,b.day)))return true;}}return false;}
  bool _isWorkingDay(DateTime d){final h=_doctorData['workingHours'];if(h is! Map||h.isEmpty)return true;final x=h[_dayName(d)];return x is Map?x['enabled']!=false:true;}
  int _clockMinutes(dynamic value,{int fallback=0}){final p=value.toString().split(':');if(p.length<2)return fallback;final h=int.tryParse(p[0])??fallback~/60;final m=int.tryParse(p[1])??fallback%60;return h*60+m;}
  Future<void> _refreshAvailability() async {final id=widget.doctorId?.trim();if(id==null||id.isEmpty)return;final snap=await FirebaseFirestore.instance.collection('appointments').where('doctorId',isEqualTo:id).get();final booked=<String>{};for(final x in snap.docs){final d=x.data();final raw=d['date'];DateTime? dt=raw is Timestamp?raw.toDate():DateTime.tryParse(raw?.toString()??'');if(dt!=null&&dt.year==_date.year&&dt.month==_date.month&&dt.day==_date.day&&d['status']?.toString()!='cancelled')booked.add(d['time']?.toString()??'');}final h=_doctorData['workingHours'];var start=9*60;var end=18*60;final day=h is Map?h[_dayName(_date)]:null;if(day is Map){if(day['enabled']==false){if(mounted)setState(()=>_availableTimes=[]);return;}start=_clockMinutes(day['start']??day['from']??'09:00',fallback:9*60);end=_clockMinutes(day['end']??day['to']??'18:00',fallback:18*60);}final now=DateTime.now();final selectedIsToday=_date.year==now.year&&_date.month==now.month&&_date.day==now.day;final slots=_times.where((t){final minute=_clockMinutes(t);final futureEnough=!selectedIsToday||minute>now.hour*60+now.minute;return minute>=start&&minute<end&&futureEnough&&!booked.contains(t);}).toList();if(mounted)setState((){_availableTimes=slots;if(!_availableTimes.contains(_time))_time=_availableTimes.isNotEmpty?_availableTimes.first:'';});}

  Future<void> _bookAndPay() async {
    if (widget.doctorId == null || widget.doctorId!.trim().isEmpty || _time.isEmpty || _availableTimes.isEmpty) { ToastService.showError(_t('لا يوجد وقت متاح للحجز في هذا اليوم')); return; }
    setState(() => _saving = true);
    try {
      final result = await _functions.httpsCallable('createAppointment').call({'doctorId': widget.doctorId!.trim(), 'date': DateTime(_date.year,_date.month,_date.day,12).toUtc().toIso8601String(), 'time': _time, 'type': 'in_person', 'notes': ''});
      final data = Map<String, dynamic>.from(result.data as Map);
      final appointmentId = data['appointmentId']?.toString() ?? '';
      if (appointmentId.isEmpty) throw Exception(_t('لم يتم إنشاء الموعد'));
      if (_fee > 0) await _functions.httpsCallable('payAppointment').call({'appointmentId': appointmentId, 'idempotencyKey': 'appointment-$appointmentId'});
      if (!mounted) return;
      ToastService.showSuccess(_t('تم حجز الموعد والدفع بنجاح'));
      Navigator.pop(context, appointmentId);
    } on FirebaseFunctionsException catch (e) {
      debugPrint('Booking payment failed (${e.code}): ${e.message}');
      if (mounted) ToastService.showError(_t('تعذر إتمام الحجز والدفع'));
    } catch (e, stackTrace) {
      debugPrint('Booking payment failed: $e\n$stackTrace');
      if (mounted) ToastService.showError(_t('تعذر إتمام العملية'));
    }
    finally { if (mounted) setState(() => _saving = false); }
  }

  Future<void> _pickDate() async { final now=DateTime.now(); final d=await showDatePicker(context:context,locale:AppStrings.of(context).locale,initialDate:_date.isBefore(DateTime(now.year,now.month,now.day))?now:_date,firstDate:now,lastDate:now.add(const Duration(days:60)),selectableDayPredicate:(day)=>_isWorkingDay(day)&&!_isVacation(day));if(d!=null){setState(()=>_date=d);await _refreshAvailability();}}

  @override Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: Center(child: CircularProgressIndicator(color: AppColors.primary)));
    if (_error != null) return Scaffold(appBar: AppBar(title: Text(_t('حجز موعد'))), body: Center(child: Text(_t(_error!))));
    return Scaffold(appBar: AppBar(title: Text(_t('حجز ودفع الموعد')), backgroundColor: AppColors.primary, foregroundColor: Colors.white), body: ListView(padding: const EdgeInsets.all(16), children: [
      Card(child: ListTile(leading: const CircleAvatar(child: Icon(Icons.medical_services_outlined)), title: Text(_doctorName, style: const TextStyle(fontWeight: FontWeight.bold)), subtitle: Text(_t(_specialty)), trailing: Text(_fee > 0 ? AppStrings.of(context).formatCurrency(_fee) : _t('مجاني'), style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.bold)))),
      const SizedBox(height: 18),
      ListTile(leading: const Icon(Icons.calendar_today, color: AppColors.primary), title: Text(_t('التاريخ')), subtitle: Text('${_dayName(_date)} — ${_date.day}/${_date.month}/${_date.year}'), onTap: _pickDate),
      DropdownButtonFormField<String>(value:_availableTimes.contains(_time)?_time:null,decoration:InputDecoration(labelText:_t('الوقت المتاح'),helperText:_availableTimes.isEmpty?_t('لا توجد مواعيد متاحة لهذا اليوم'):_t('الأوقات متوافقة مع دوام الطبيب والحجوزات الحالية'),border:const OutlineInputBorder()),items:_availableTimes.map((t)=>DropdownMenuItem(value:t,child:Text(t))).toList(),onChanged:(v){if(v!=null)setState(()=>_time=v);}),
      const SizedBox(height: 20),
      Container(padding: const EdgeInsets.all(16), decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14)), child: Column(children: [Row(children: [const Icon(Icons.account_balance_wallet_outlined, color: AppColors.primary), const SizedBox(width: 8), Expanded(child: Text(_t('سيتم الخصم من محفظة صحتك وإصدار فاتورة إلكترونية.')))]), if (_fee > 0) ...[const Divider(height: 24), Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(_t('قيمة الموعد')), Text(AppStrings.of(context).formatCurrency(_fee), style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.primary))])]])),
      const SizedBox(height: 18),
      SizedBox(height: 52, child: ElevatedButton.icon(onPressed: _saving ? null : _bookAndPay, icon: _saving ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.lock_outline), label: Text(_saving ? _t('جارٍ الحجز والدفع...') : _t('حجز ودفع من المحفظة')), style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: Colors.white))),
    ]));
  }
}
