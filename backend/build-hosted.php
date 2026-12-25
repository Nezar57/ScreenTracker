<?php
// Build a single public endpoint. The hosting credential stays outside public_html.
$code=file_get_contents(__DIR__.'/index.php');
$schema=str_replace('CREATE TABLE ','CREATE TABLE IF NOT EXISTS ',file_get_contents(__DIR__.'/schema.sql'));
$setup=<<<'PHP'
 if(empty($_SERVER['HTTPS'])||$_SERVER['HTTPS']==='off')fail('HTTPS required',403);
 [$dsn,$username,$password]=require dirname(__DIR__,2).'/st-private-db.php';
 $db=new PDO($dsn,$username,$password,[PDO::ATTR_ERRMODE=>PDO::ERRMODE_EXCEPTION,PDO::ATTR_EMULATE_PREPARES=>false,PDO::ATTR_DEFAULT_FETCH_MODE=>PDO::FETCH_ASSOC]);
 unset($password);
 try{queryDb('SELECT 1 FROM auth_rate LIMIT 0');}
 catch(PDOException $e){
 if($e->getCode()!=='42S02')throw $e;
 $db->exec(SETUP_SQL);
 $db->exec('CREATE TABLE IF NOT EXISTS auth_rate (bucket CHAR(64) PRIMARY KEY, hits INT NOT NULL, expires BIGINT NOT NULL, INDEX(expires)) ENGINE=InnoDB');
 }
 if($a==='login'||$a==='register'){
 $bucket=hash('sha256',$_SERVER['REMOTE_ADDR'].'|'.$a.'|'.intdiv(time(),900));
 queryDb('INSERT INTO auth_rate VALUES(?,1,?) ON DUPLICATE KEY UPDATE hits=hits+1',$bucket,time()+1800);
 if(queryDb('SELECT hits FROM auth_rate WHERE bucket=?',$bucket)->fetchColumn()>($a==='register'?6:25))fail('Too many requests. Try again in 15 minutes.',429);
 queryDb('DELETE FROM auth_rate WHERE expires<? LIMIT 100',time());
 queryDb('DELETE FROM sessions WHERE expires<UTC_TIMESTAMP() LIMIT 100');
 }
PHP;
$start=strpos($code," if(!getenv('ST_DSN')");
$end=strpos($code," if(\$a==='login'");
if(!$start||!$end)throw new Exception('Unexpected backend layout');
$code=substr($code,0,$start).str_replace('SETUP_SQL',var_export($schema,true),$setup)."\n".substr($code,$end);
$code=str_replace('):never','):void',$code);
$code=str_replace("if(getenv('ST_FIREBASE')","if(is_file(__DIR__.'/notify.php')&&getenv('ST_FIREBASE')",$code);
$dir=__DIR__.'/../dist/hosted';
if(!is_dir($dir))mkdir($dir,0750,true);
file_put_contents($dir.'/index.php',$code);
