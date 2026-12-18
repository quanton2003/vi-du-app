package com.example.vi_du

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract as Docs
import android.provider.DocumentsContract.Document as Doc
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.security.KeyStore
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.concurrent.Executors
import javax.crypto.*
import javax.crypto.spec.*

class LocalBackup(private val activity: Activity) {
    private val prefs = activity.getSharedPreferences("vidu_backup", Activity.MODE_PRIVATE)
    private val resolver = activity.contentResolver
    private val flags = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
    private var request: MethodChannel.Result? = null
    private var initial: Map<*,*>? = null

    companion object {
        const val PICK = 8734
        private val writer = Executors.newSingleThreadExecutor()
        private val legacyName = Regex("""ViDu-\d{8}-\d{6}-\d{3}-[0-9a-f]{8}\.json""")
    }
    private fun b64(bytes: ByteArray) = Base64.encodeToString(bytes, Base64.NO_WRAP)
    private fun decode(s: String) = Base64.decode(s, Base64.NO_WRAP)
    private fun hash(bytes: ByteArray) = b64(MessageDigest.getInstance("SHA-256").digest(bytes))

    private fun keyStoreKey(): SecretKey {
        val alias = "vidu.local.v1"
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(alias, null) as? SecretKey)?.let { return it }
        val generator = KeyGenerator.getInstance("AES","AndroidKeyStore")
        generator.init(KeyGenParameterSpec.Builder(alias,KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).build())
        return generator.generateKey()
    }
    private fun derive(password:String,salt:String): SecretKey {
        require(password.length >= 10 && decode(salt).size == 16)
        val spec = PBEKeySpec(password.toCharArray(),decode(salt),210000,256)
        return try { SecretKeySpec(SecretKeyFactory.getInstance("PBKDF2WithHmacSHA256").generateSecret(spec).encoded,"AES") }
        finally { spec.clearPassword() }
    }
    private fun seal(key:SecretKey,data:ByteArray):String {
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.ENCRYPT_MODE,key)
        return b64(c.iv + c.doFinal(data))
    }
    private fun unseal(key:SecretKey,s:String):ByteArray {
        val bytes=decode(s)
        val c=Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.DECRYPT_MODE,key,GCMParameterSpec(128,bytes,0,12))
        return c.doFinal(bytes,12,bytes.size-12)
    }

    private data class Item(val uri:Uri,val name:String,val size:Long,val modified:Long)
    private fun children(dir:Uri):List<Item>{
        val list=mutableListOf<Item>()
        val query=Docs.buildChildDocumentsUriUsingTree(dir,Docs.getDocumentId(dir))
        requireNotNull(resolver.query(query,arrayOf(Doc.COLUMN_DOCUMENT_ID,Doc.COLUMN_DISPLAY_NAME,Doc.COLUMN_SIZE,Doc.COLUMN_LAST_MODIFIED),null,null,null)).use {
            while(it.moveToNext())list.add(Item(Docs.buildDocumentUriUsingTree(dir,it.getString(0)),it.getString(1),it.getLong(2),it.getLong(3)))
        }
        return list
    }
    private fun readBytes(uri:Uri):ByteArray = requireNotNull(resolver.openInputStream(uri)).use { it.readBytes() }
    private fun root(tree:Uri)=Docs.buildDocumentUriUsingTree(tree,Docs.getTreeDocumentId(tree))

    private inner class Folder(val profile:String,val tree:Uri,val dir:Uri):SafeCopies.Folder {
        private val files=children(dir).associateBy { it.name }.toMutableMap()
        override fun read(name:String):ByteArray? {
            val item=files[name] ?: return null
            return readBytes(item.uri)
        }
        override fun write(name:String,data:ByteArray) {
            val existing=files[name]
            val target=existing?.uri ?: requireNotNull(Docs.createDocument(resolver,dir,"application/json",name))
            if(existing==null){
                val actual=children(dir).single { it.uri==target }
                if(actual.name!=name){
                    Docs.deleteDocument(resolver,target)
                    throw IOException("Name collision")
                }
                files[name]=actual
            }
            val saved=prefs.getString("$profile.$name",null)
            if(existing!=null && saved!=target.toString() && !valid(readBytes(target)))throw IOException("Unknown file")
            try{
                requireNotNull(resolver.openOutputStream(target,"wt")).use { it.write(data);it.flush() }
                if(!prefs.edit().putString("$profile.$name",target.toString()).commit())throw IOException("URI")
            }catch(e:Exception){
                if(existing==null)runCatching{Docs.deleteDocument(resolver,target)}
                throw IOException(e)
            }
        }
        override fun valid(data:ByteArray):Boolean = runCatching {
            val obj=JSONObject(String(data,Charsets.UTF_8))
            require(obj.getString("profile")==profile)
            val bytes=if(obj.has("cipher")){
                val key=SecretKeySpec(unseal(keyStoreKey(),prefs.getString("$profile.wrap",null)!!),"AES")
                unseal(key,obj.getString("cipher"))
            }else obj.getString("payload").toByteArray()
            val book=JSONObject(String(bytes,Charsets.UTF_8))
            obj.getString("sha256")==hash(bytes) && book.getInt("version")==2 && book.has("entries") && book.has("loans") && book.has("categories")
        }.getOrDefault(false)
    }

    fun attach(channel:MethodChannel){
        channel.setMethodCallHandler { call,reply ->
            val args=call.arguments as? Map<*,*> ?: emptyMap<String,String>()
            if(call.method=="enable"){
                if(request!=null){reply.error("busy",null,null);return@setMethodCallHandler}
                request=reply;initial=args
                try{
                    activity.startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
                        .putExtra(Intent.EXTRA_LOCAL_ONLY,true)
                        .addFlags(flags or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or Intent.FLAG_GRANT_PREFIX_URI_PERMISSION),PICK)
                }catch(_:Exception){request=null;initial=null;reply.error("picker",null,null)}
            }else dispatch(call.method,args,reply,null)
        }
    }
    fun picked(code:Int,intent:Intent?){
        val reply=request ?: return
        val args=initial!!
        request=null;initial=null
        val tree=intent?.data
        if(code!=Activity.RESULT_OK || tree==null){reply.success(false);return}
        dispatch("enable",args,reply,tree)
    }
    private fun dispatch(method:String,args:Map<*,*>,reply:MethodChannel.Result,chosen:Uri?){
        writer.execute {
            try{
                val result=perform(method,args,chosen)
                activity.runOnUiThread{reply.success(result)}
            }catch(_:Exception){activity.runOnUiThread{reply.error("storage",null,null)}}
        }
    }

    private fun perform(method:String,args:Map<*,*>,chosen:Uri?):Any? {
        val p=args["profile"] as String
        require(p.matches(Regex("[a-f0-9]{64}")))
        val password=args["password"] as? String
        if(method=="decode"){
            val obj=JSONObject(args["data"] as String)
            val bytes=if(obj.has("cipher")){
                val salt=obj.getString("salt")
                val key=if(password!=null)derive(password,salt) else {
                    require(obj.getString("profile")==p && prefs.getString("$p.salt",null)==salt)
                    SecretKeySpec(unseal(keyStoreKey(),prefs.getString("$p.wrap",null)!!),"AES")
                }
                unseal(key,obj.getString("cipher"))
            }else obj.getString("payload").toByteArray()
            require(hash(bytes)==obj.getString("sha256"))
            return String(bytes,Charsets.UTF_8)
        }
        if(method=="disable"){
            prefs.edit().putBoolean("$p.enabled",false).commit()
            return false
        }
        val legacy=prefs.getString("tree",null)
        if(legacy!=null && method=="status"){
            // Preserve the existing grant once, without sharing it with other profiles.
            prefs.edit().putString("$p.tree",legacy).putBoolean("$p.enabled",true).remove("tree").commit()
        }
        val saved=prefs.getString("$p.tree",null)
        val tree=chosen ?: saved?.let{Uri.parse(it)}
        val enabled=prefs.getBoolean("$p.enabled",false)
        if(method=="status"){
            val prior=prefs.getString("activeProfile",null)
            val changed=prior!=null && prior!=p
            val edit=prefs.edit().putString("activeProfile",p)
            // Shared local wallets must never silently overwrite another profile on account switch.
            if(changed)edit.putBoolean("$p.enabled",false)
            require(edit.commit())
            return !changed && enabled && tree!=null
        }
        if(method=="info")return mapOf("time" to prefs.getLong("$p.time",0),"size" to prefs.getLong("$p.size",0),
            "location" to prefs.getString("$p.location",""),"encrypted" to prefs.contains("$p.wrap"))
        requireNotNull(tree)
        if(chosen!=null){
            require(tree.authority=="com.android.externalstorage.documents")
            val path=Docs.getTreeDocumentId(tree).substringAfter(':').trim('/')
            require(path.isNotEmpty()&&!path.startsWith("Android",true))
            resolver.takePersistableUriPermission(tree,flags)
        }
        val base=root(tree)
        if(method=="legacy"||method=="legacyRead"||method=="cleanup"){
            val items=children(base).filter{legacyName.matches(it.name)&&it.size in 1L..16000000L}.sortedByDescending{it.name}
            if(method=="legacy")return items.map{mapOf("name" to it.name,"size" to it.size,"modified" to it.modified)}
            if(method=="legacyRead")return String(readBytes(items.single{it.name==args["name"]}.uri),Charsets.UTF_8)
            val requested=args["files"] as Map<*,*>
            val protected=args["keep"] as Map<*,*>
            require(protected.size==2)
            for((name,digest) in protected)require(hash(readBytes(items.single{it.name==name}.uri))==digest)
            var removed=0
            for(i in items){
                if(i.name in requested && i.name !in protected && hash(readBytes(i.uri))==requested[i.name]){
                    if(Docs.deleteDocument(resolver,i.uri))removed++
                }
            }
            return removed
        }
        val same=saved==tree.toString()
        val folderName="ViDu-"+p.take(24)
        val existing=if(same)prefs.getString("$p.dir",null)?.let{Uri.parse(it)} else null
        val dir=existing ?: children(base).firstOrNull{it.name==folderName}?.uri
            ?: requireNotNull(Docs.createDocument(resolver,base,Doc.MIME_TYPE_DIR,folderName))
        if(method=="openFolder"){
            activity.startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(dir,Doc.MIME_TYPE_DIR).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
            return true
        }
        val folder=Folder(p,tree,dir)
        if(method=="recover"){
            for(name in listOf(SafeCopies.LIVE,SafeCopies.PREVIOUS)){
                val data=runCatching{folder.read(name)}.getOrNull() ?: continue
                if(folder.valid(data))return mapOf("data" to String(data,Charsets.UTF_8),"name" to name)
            }
            throw IOException("No copy")
        }
        require(chosen!=null||enabled)
        val raw=args["data"] as String
        val digest=hash(raw.toByteArray())
        val old=folder.read(SafeCopies.LIVE)
        if(old!=null && !same && runCatching { JSONObject(String(old,Charsets.UTF_8)).getString("sha256") }.getOrNull()!=digest){
            throw IOException("Restore the existing wallet or select an empty directory first")
        }
        val originalWrap=prefs.getString("$p.wrap",null)
        val originalSalt=prefs.getString("$p.salt",null)
        var wrap=originalWrap
        var salt=originalSalt
        if(password!=null){
            salt=originalSalt?:b64(ByteArray(16).apply{SecureRandom().nextBytes(this)})
            val key=derive(password,salt)
            if(originalWrap!=null)require(key.encoded.contentEquals(unseal(keyStoreKey(),originalWrap)))
            wrap=seal(keyStoreKey(),key.encoded)
        }
        if(old!=null && originalWrap==null && password!=null && runCatching { JSONObject(String(old,Charsets.UTF_8)).has("cipher") }.getOrDefault(false)){
            val stored=JSONObject(String(old,Charsets.UTF_8))
            salt=stored.getString("salt")
            val key=derive(password,salt)
            unseal(key,stored.getString("cipher"))
            wrap=seal(keyStoreKey(),key.encoded)
        }
        if(wrap!=null)require(prefs.edit().putString("$p.wrap",wrap).putString("$p.salt",salt).commit())
        val unchanged=old!=null&&folder.valid(old)&&JSONObject(String(old,Charsets.UTF_8)).let{
            it.getString("sha256")==digest && it.has("cipher")== (wrap!=null)
        }
        val size:Long
        if(unchanged){
            size=old!!.size.toLong()
        }else{
            val obj=JSONObject().put("viduBackup",1).put("sha256",digest).put("profile",p)
            if(wrap!=null){
                val key=SecretKeySpec(unseal(keyStoreKey(),wrap),"AES")
                obj.put("salt",salt).put("cipher",seal(key,raw.toByteArray()))
            }else obj.put("payload",raw)
            val temp=File.createTempFile("vidu-stage-", ".tmp",activity.cacheDir)
            try{
                temp.outputStream().use{it.write(obj.toString().toByteArray());it.fd.sync()}
                size=temp.length()
                SafeCopies.rotate(folder,temp.readBytes())
            }finally{temp.delete()}
        }
        val time=if(unchanged&&same)prefs.getLong("$p.time",System.currentTimeMillis()) else System.currentTimeMillis()
        require(prefs.edit().putString("$p.tree",tree.toString()).putString("$p.dir",dir.toString())
            .putBoolean("$p.enabled",true).putLong("$p.size",size).putLong("$p.time",time)
            .putString("$p.location",Docs.getDocumentId(dir)).commit())
        return true
    }
}
