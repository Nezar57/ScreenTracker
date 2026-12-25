<?php
declare(strict_types=1);
ini_set('display_errors','0');
header('Content-Type: application/json');
header('Cache-Control: no-store');
function reply(array $a=[],int $status=200):never{
 http_response_code($status); echo json_encode($a ?: (object)[]); exit;
}
function fail(string $s='Invalid request',int $status=400):never{reply(['error'=>$s],$status);}
function queryDb(string $sql,...$params):PDOStatement{
 global $db;
 $q=$db->prepare($sql);$q->execute($params);return $q;
}
function validDay($s):bool{
 return is_string($s)&&preg_match('/^20[0-9]{2}-[0-9]{2}-[0-9]{2}$/D',$s)&&date('Y-m-d',strtotime($s))===$s;
}
try{
 if($_SERVER['REQUEST_METHOD']!=='POST'||!str_starts_with($_SERVER['CONTENT_TYPE']??'','application/json'))fail();
 $p=json_decode(file_get_contents('php://input',false,null,0,262145),true);
 if(!is_array($p))fail();
 $a=$p['action']??'';
 if(!getenv('ST_DSN'))fail('Server not configured',503);
 $db=new PDO(getenv('ST_DSN'),getenv('ST_USER'),getenv('ST_PASS')?:'',[PDO::ATTR_EMULATE_PREPARES=>false,PDO::ATTR_DEFAULT_FETCH_MODE=>PDO::FETCH_ASSOC]);
 if($a==='login'||$a==='register'){
 $mail=strtolower(trim((string)($p['email']??'')));$pw=$p['password']??'';
 if(!filter_var($mail,FILTER_VALIDATE_EMAIL)||strlen($mail)>254||!is_string($pw)||strlen($pw)<10||strlen($pw)>72||str_contains($pw,"\0"))fail('Use a valid email and a password of 10–72 bytes.');
 if($a==='register'){
 try{queryDb('INSERT INTO users(email,hash) VALUES(?,?)',$mail,password_hash($pw,PASSWORD_DEFAULT));}
 catch(PDOException $e){if($e->getCode()==='23000')fail('Email unavailable');throw $e;}
 }
 $u=queryDb('SELECT * FROM users WHERE email=?',$mail)->fetch();
 if(!$u||!password_verify($pw,$u['hash']))fail('Incorrect email or password',401);
 $token=bin2hex(random_bytes(32));
 queryDb('INSERT INTO sessions(digest,uid,expires) VALUES(?,?,UTC_TIMESTAMP()+INTERVAL 180 DAY)',hash('sha256',$token),$u['id']);
 reply(['token'=>$token,'uid'=>(int)$u['id'],'goal'=>(int)$u['goal']]);
 }
 $digest=hash('sha256',(string)($p['token']??''));
 $uid=queryDb('SELECT uid FROM sessions WHERE digest=? AND expires>UTC_TIMESTAMP()',$digest)->fetchColumn();
 if(!$uid)fail('Session expired. Sign in again.',401);
 switch($a){
 case 'logout': queryDb('DELETE FROM sessions WHERE digest=?',$digest);reply();
 case 'push':
 $id=$p['id']??'';
 if(!is_string($id)||!preg_match('/^[!-~]{10,512}$/D',$id))fail();
 $db->beginTransaction();
 queryDb('UPDATE sessions SET push_id=NULL WHERE push_id=?',$id);
 queryDb('UPDATE sessions SET push_id=? WHERE digest=?',$id,$digest);
 $db->commit();reply();
 case 'stats':
 $day=$p['day']??'';$span=$p['span']??1;
 if(!validDay($day)||!in_array($span,[1,7,30],true))fail();
 $start=date('Y-m-d',strtotime($day.' -'.($span-1).' days'));
 $apps=queryDb('SELECT TRIM(LEADING ":" FROM app) AS app, SUM(seconds) seconds FROM activity WHERE uid=? AND day BETWEEN ? AND ? GROUP BY 1 ORDER BY seconds DESC',$uid,$start,$day)->fetchAll();
 foreach($apps as &$row)$row['seconds']=(int)$row['seconds'];
 $elapsed=queryDb('SELECT SUM(seconds) FROM activity WHERE uid=? AND day BETWEEN ? AND ? AND app NOT LIKE ":%"',$uid,$start,$day)->fetchColumn();
 reply(['elapsed'=>(int)$elapsed,'apps'=>$apps,'last'=>queryDb('SELECT MAX(uploaded) FROM activity WHERE uid=?',$uid)->fetchColumn()]);
 case 'sync':
 $rows=$p['rows']??null;
 if(!is_array($rows)||!count($rows)||count($rows)>250)fail();
 $db->beginTransaction();
 foreach($rows as $r){
 foreach(['rid','device','app','day','seconds'] as $key)if(!isset($r[$key]))fail();
 if(!preg_match('/^[a-f0-9]{32}$/D',$r['rid'])||!preg_match('/^[a-f0-9]{32}$/D',$r['device'])||!validDay($r['day'])||!is_string($r['app'])||!strlen($r['app'])||mb_strlen($r['app'])>128||!is_int($r['seconds'])||$r['seconds']<1||$r['seconds']>60)fail();
 queryDb('INSERT INTO activity(uid,rid,device,day,app,seconds,uploaded) VALUES(?,?,?,?,?,?,UTC_TIMESTAMP()) ON DUPLICATE KEY UPDATE rid=rid',$uid,$r['rid'],$r['device'],$r['day'],$r['app'],$r['seconds']);
 }
 $db->commit();
 $today=$p['today']??'';
 if(getenv('ST_FIREBASE')&&validDay($today)){
 try{require __DIR__.'/notify.php';notifyGoal($uid,$today);}catch(Throwable $e){error_log('ScreenTracker notification failed');}
 }
 reply(['ok'=>true]);
 default:fail();
 }
}catch(Throwable $e){error_log('ScreenTracker API error '.$e->getCode());fail('Server error',500);}
