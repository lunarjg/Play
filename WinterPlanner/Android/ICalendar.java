package io.github.lunarjg.winterplanner;

import java.time.*;
import java.time.format.*;
import java.io.*;
import java.nio.*;
import java.nio.charset.StandardCharsets;
import java.util.*;
import org.json.*;

/** Import standalone occurrences only. Never follow URLs or process alarms. */
final class ICalendar {
    final JSONArray rows=new JSONArray();
    int skipped;
    private static final DateTimeFormatter TIME=DateTimeFormatter.ofPattern("uuuuMMdd'T'HHmmss",Locale.ROOT)
        .withResolverStyle(ResolverStyle.STRICT);
    private static final Set<String> UNSUPPORTED=new HashSet<>(Arrays.asList("RRULE","RDATE","EXDATE","RECURRENCE-ID","DURATION","EXRULE"));
    private static final class Field {
        final String header,value;
        Field(String h,String v){header=h;value=v;}
        String param(String key){
            for(String option:header.split(";")){
                int eq=option.indexOf('=');
                if(eq>0&&key.equalsIgnoreCase(option.substring(0,eq)))return option.substring(eq+1).replace("\"","");
            }
            return "";
        }
        Instant instant(ZoneId local){
            String tz=param("TZID");
            boolean utc=value.endsWith("Z");
            if(utc&&!tz.isEmpty())throw new IllegalArgumentException();
            ZoneId zone=utc?ZoneOffset.UTC:tz.isEmpty()?local:ZoneId.of(tz);
            LocalDateTime t=LocalDateTime.parse(utc?value.substring(0,value.length()-1):value,TIME);
            if(zone.getRules().getValidOffsets(t).size()!=1)throw new IllegalArgumentException();
            return t.atZone(zone).toInstant();
        }
    }
    private static String unescape(String input){
        StringBuilder result=new StringBuilder();
        for(int i=0;i<input.length();i++){
            char c=input.charAt(i);
            if(c=='\\'&&i+1<input.length()){
                c=input.charAt(++i);
                if(c=='n'||c=='N')c='\n';
            }
            result.append(c);
        }
        return result.toString();
    }
    private static JSONObject parse(Map<String,Field> fields,ZoneId local)throws Exception{
        Field start=fields.get("DTSTART"),end=fields.get("DTEND");
        if(start==null||fields.containsKey("STATUS")&&"CANCELLED".equalsIgnoreCase(fields.get("STATUS").value))return null;
        String title=fields.containsKey("SUMMARY")?unescape(fields.get("SUMMARY").value).trim():"";
        String note=fields.containsKey("DESCRIPTION")?unescape(fields.get("DESCRIPTION").value):"";
        if(title.length()>500||note.length()>100000)return null;
        boolean all=start.value.length()==8;
        for(Field f:new Field[]{start,end})if(f!=null&&!f.param("VALUE").isEmpty()&&
            !f.param("VALUE").equalsIgnoreCase(all?"DATE":"DATE-TIME"))return null;
        LocalDate first,last;
        long begin=0,finish=0;
        if(all){
            first=LocalDate.parse(start.value,DateTimeFormatter.BASIC_ISO_DATE);
            last=end==null?first:LocalDate.parse(end.value,DateTimeFormatter.BASIC_ISO_DATE).minusDays(1);
        }else{
            if(end==null)return null;
            Instant a=start.instant(local),b=end.instant(local);
            if(!b.isAfter(a))return null;
            first=a.atZone(local).toLocalDate();last=b.atZone(local).toLocalDate();
            begin=a.getEpochSecond();finish=b.getEpochSecond();
        }
        if(first.getYear()<1900||last.getYear()>2200||last.isBefore(first)||last.isAfter(first.plusDays(3660)))return null;
        return new JSONObject().put("first",first.toString()).put("last",last.toString()).put("begin",begin)
            .put("finish",finish).put("allDay",all).put("title",title.isEmpty()?"제목 없음":title)
            .put("calendar","ICS").put("note",note);
    }
    ICalendar(byte[] input,ZoneId local)throws Exception{
        if(input.length>4*1024*1024)throw new IOException("ICS는 4 MB까지 지원합니다.");
        // Unfold before UTF-8 decoding because exporters can split a multi-byte character.
        ByteArrayOutputStream unfolded=new ByteArrayOutputStream(input.length);
        for(int i=0;i<input.length;i++){
            int c=input[i]&255;
            if(c==13||c==10){
                if(c==13&&i+1<input.length&&input[i+1]==10)i++;
                if(i+1<input.length&&(input[i+1]==32||input[i+1]==9)){i++;continue;}
                c=10;
            }
            unfolded.write(c);
        }
        String text=StandardCharsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(unfolded.toByteArray())).toString();
        BufferedReader reader=new BufferedReader(new StringReader(text.startsWith("\ufeff")?text.substring(1):text));
        Map<String,Field> event=null;
        ArrayList<JSONObject> group=null;
        boolean invalid=false,cancel=false;
        int nested=0;
        for(String line;(line=reader.readLine())!=null;){
            int split=line.indexOf(':');if(split<1)continue;
            String h=line.substring(0,split),v=line.substring(split+1);
            int semi=h.indexOf(';');String key=(semi<0?h:h.substring(0,semi)).toUpperCase(Locale.ROOT);
            if(line.equalsIgnoreCase("BEGIN:VCALENDAR")){
                if(group!=null)throw new IOException("중첩된 캘린더입니다.");
                group=new ArrayList<>();cancel=false;
            }else if(group==null)continue;
            else if(line.equalsIgnoreCase("END:VCALENDAR")){
                if(event!=null){skipped++;event=null;}
                if(cancel)skipped+=group.size();else for(JSONObject row:group)rows.put(row);
                group=null;
            }else if(event==null){
                if(line.equalsIgnoreCase("METHOD:CANCEL"))cancel=true;
                if(line.equalsIgnoreCase("BEGIN:VEVENT")){event=new HashMap<>();invalid=false;nested=0;}
            }else if(line.equalsIgnoreCase("END:VEVENT")){
                JSONObject row=null;
                if(!invalid&&nested==0)try{row=parse(event,local);}catch(DateTimeException|IllegalArgumentException ignored){}
                if(row==null)skipped++;else group.add(row);
                if(rows.length()+group.size()>1500)throw new IOException("파일당 1,500개 일정까지 선택할 수 있습니다.");
                event=null;
            }else if(key.equals("BEGIN"))nested++;
            else if(key.equals("END")){if(--nested<0)invalid=true;}
            else if(nested==0){
                if(UNSUPPORTED.contains(key)||h.toUpperCase(Locale.ROOT).contains("ENCODING="))invalid=true;
                if(Arrays.asList("SUMMARY","DTSTART","DTEND","DESCRIPTION","STATUS").contains(key)
                    &&event.put(key,new Field(h,v))!=null)invalid=true;
            }
        }
        if(group!=null||rows.length()+skipped==0)throw new IOException("완전한 ICS 일정 파일을 선택하세요.");
    }
}
