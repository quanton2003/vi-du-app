import com.example.vi_du.SafeCopies;
import java.io.IOException;
import java.nio.file.*;
import java.util.Arrays;
import static com.example.vi_du.SafeCopies.*;

public class RotationTest {
 static class Disk implements Folder {
  Path dir;
  int writes;
  String fail;
  Disk(Path dir) throws IOException {this.dir=Files.createDirectories(dir);}
  public byte[] read(String name) throws IOException {
   Path p=dir.resolve(name);return Files.exists(p)?Files.readAllBytes(p):null;
  }
  public void write(String name,byte[] data)throws IOException {
   writes++;
   if(name.equals(fail)){fail=null;Files.write(dir.resolve(name),new byte[0]);throw new IOException("interrupted");}
   Files.write(dir.resolve(name),data);
  }
  public boolean valid(byte[] b){return b!=null&&b.length>2&&b[0]=='{';}
 }
 static byte[] sample(int n){return ("{\"version\":2,\"opening\":"+n+"}").getBytes();}
 static void check(boolean ok){if(!ok)throw new AssertionError();}
 public static void main(String[] args)throws Exception {
  Path root=Files.createTempDirectory(Paths.get("build"),"copies");
  for(String p:new String[]{"guest","accountA","accountB"}){
   Disk f=new Disk(root.resolve(p));
   for(int n=1;n<=20;n++)SafeCopies.rotate(f,sample(n));
   try(var files=Files.list(f.dir)){check(files.count()==2);}
   check(Arrays.equals(f.read(LIVE),sample(20))&&Arrays.equals(f.read(PREVIOUS),sample(19)));
   int count=f.writes;SafeCopies.rotate(f,sample(20));check(count==f.writes);
   f.write(LIVE,new byte[0]);check(!f.valid(f.read(LIVE))&&Arrays.equals(f.read(PREVIOUS),sample(19)));
   SafeCopies.rotate(f,sample(21));check(Arrays.equals(f.read(PREVIOUS),sample(19)));
   for(String target:new String[]{LIVE,PREVIOUS}){
    f.fail=target;
    try{SafeCopies.rotate(f,sample(22));throw new AssertionError();}catch(IOException expected){}
    check(Arrays.equals(f.read(LIVE),sample(21)));
   }
   System.out.println(p+" 20 rotations, two names, duplicate skip, damaged latest, interrupted writes OK");
  }
 }
}
