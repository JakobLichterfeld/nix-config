let
  # post-quantum keys only: age refuses to mix them with classic keys in one file
  # created with age-keygen -pq | age -p -o ~/.config/age/jakob_pq.age
  jakob = "age1pq1ydvh74zmtc9ls293wug3dpkzlezn6yav32qgcyrgs9f7eyzz3mennyavxcaffqlxyxazw7qhj66zw32mwf0sfr5phg3g09aq3edhm355shhcxkhjz5vqzw4uuhjxdyvuq7zxv02qjtx9u29pahrneg2txnprrqepx3u469x0s92ngs23jj49h33t8qgw6z6afhd52zjhhk7zsm5fsx0p42wwhdr2q0p237zx8f7pgeau6s2mvtfhht6jedqd5m5d6kwffhz2jd3htrw823tl2kqjwsjyx5ux2r5njgdnqnkl5hfw39mgfepeswuz4a4fkzzrqt3edf3n8usk09fs9y08hy2jqyrrp3mz5xjjwj9u2eune2uk4xpt9ysugcg86wyclrwgsar2gefgjvpwcwn05333cgmfdxcdstleey8kzvyceu4g3ztvzsr6s8f4kftlcfy04xufjjfu2wwsyr438x3lh09clezs0lfufucn8v5zwv089dtzvvr5y8lhr7d0wwr3n0x5p9uq29ncl5d30xgketwtzenrd25hsg6z8u2pds2mzzdajqaptt97u9jy4hn9fekyvkmpdqker337h23428wjqxsggksatzkae9jl0cutgf5yvem8vukf422ln2zfhlq6m9fvn5phy2m5hfk82rytpu4rm8rp2rj4y9wkfz8kr323xj2uftqevrd9ejd90dsew5mp8f6j9x2sygw9z0mu03c9w7p0q0q3e208jev05m8lwazmqvdmampuwuregt9ln8l63ghuhdt347ztglnjtljjxm5nux66updqpfqz47njg7hvgczxt0pru5yjk7m9txupf4rf4rf0mjp28sqlyez3e5fm09efj7qn2uuc7fex5wrsa7jce9np39akwy2lf3tat429a47pprfntxt6np6wysmj0cwrd6gnzkkngweflgz7e3pz0h6elm529sdvxlm33vf0n6mxxqu2cr8x0prq5z38xqmdr7r5g2xtyffyxzls30f6y4qv87t4h4u6skvmyy0vsaxqysg6esafev4ulacyqlazjds82zaz7pqlgkzsgj28ku4rxf386snh3yzvckfpkaccppqqe0wm8xd5qpdt5qyrftdr82k43vkr8q73y7gvahe3f0pevkmdkcnv65eg2xd02jv2x48e4p3yq6sk63n0qscdq6d346lup8lxv00hjm8cyupxxazuwayjnwn6yj5sx62ealrwh343tpyfgm4yjhx869f7rxg22zgut8jsrct32dr8qv6jad5lsrg654ht0jgttrn3s2xhmer2tf53j59cp2gq33lqvuz7zevav9eys4ec08fmkd0je8pqn9zgnuf8rjj9vuqxq5u3psw0udwdzzaelvp2tmx9xn9s42hxaeqe5wnxst9c4qpasmurpvjac3qw4qpr7np5cal7gvnv03zsgaqpuj9c9kn8qmr9fdq8f0q3cfjcgs55a0whv25tvsqhfd00dqqcxayvz8kj4cgzkv85kqlzs7gjz7v8ysvs0m5spv3xkqs38kffts2k6zc6yg483sfrg8yel72f02kvjtu5kxlrzh3h74xnh94kutryd69cfvq5rpegvjfsdd33zyvv592hdcvxndsmkt890cyclv49qx2xkpusvyxfwwdyhpn5p05ttvfvzmgs4f9deqqzfkn2j3mc5adu490s4pkv3xh6l6mygzr8exs655jfw3hev2c8jyj7egvcftl3dhmlzyuwhy635vn4jzqzvsztss6grvr5nwc6yu6f7gfqv2mrj7emszwc27tw4uc8xpsxf6w9rqxg5n4xmzqa2zhum5nr3u6z7tcua25wtc4jhh5dfypxe86jfddvaf95e80jvr4v9qwaa6vy4dyh4ul0fk0adg7az880s60f30xgag2zlhtq96tdvuhszuv3";
  # created with age-keygen -pq -o ~/.config/age/main_server_pq
  MainServer = "age1pq1wpmh3793wza5pqe32kfr9xuanw4n4x4229h0s3z02xwacccgvwjq9pd602kxqnnmucj5ffyyzcuv9ef3hxmd9dcn6274r7zzy9kqxr729a4xwrlkk699kvpprsr4eaejv70khzxf0384ku69sczhc7hntmukhwl3ku0gj92fvu3nxhug3qqmtv62gfqd32uh3r2c2uujjt3jxs3ccqnt8axfhygkuxv8s3e830ve4zasg4eh33pv4pefsk2yg2wtsj6s38rem5mnmdzfsehux2ddy5wejwulrd9z7l2grn5wftx04ygj6fu43smsvjuny2ycqjs74vd32y4nznvvmkdjtegfnfrlqavr4yruu7nfmuauf50v30dzwaxzn62rv9aq9cn5nr4qycz9kgxx342k56sqcw7qtyd8505g4f2yvxs5chd62af3zdajejhtxwtvjrp6pr9c89ku2jxfdqwdkze38ef9nlpg7ecr5v38c7xlwe7am8952z4zjq7vzln5ednqay4flz6arauzrdmnjz6a80279qaaufjrke4ptkr828wzt0jn2ggvrd3yvudj2pdf40x4jw7qsce7kxrkfaz6y2hzvmdpp2hvv6zsq55nddzv7km8yptrqddgvqf69upkpwsfzhxzc3hpgdgdwdpmw5k02deusm34x8pqftxg5qk6pat957j9n4kr50stsrmw9y8aga4xsvmrdeqkk4dfgzfvgv78aee806v5uqp23nt6tyl96erl0q5h9dd5p9nrd7j7w7kv26k9e7gannc9pzdjz032p9na4dsnawcql3fjywxurlqzjr82rpyuc966my5vjra5kmqr9tc4my8qtujh2kk2j8xfg90y53xxtgsp03anvn5fn7f49r5j8ndv6am8w7zh2gss2zhedkrvz79lkdl6s3tfvjyvh4pgkswlnsd33vwvr6x96ymvnhtpj54ujpy5z9unjf2tdkd49t33v0st5gju03xlnqvdcwqncpmzd5872252gjs2avkwtvrccs2g4uu4kzfsz78l57rxs5axmwj4zaux5tzpdw8as2tk3ctqt2e5tutayzaqnpynz6n74xsufd4hdath2uhtj8xxu3red4fpg7f6ejk6gh3yqasrdsjqjruh0am9pnmnytc4ssqgp52wcqme9u8r3yj0ckfrttp5hjagcyetqwzkwsn32d42r29my6qwfekf070uh6ma8fnmgcrjf26uepetvzh6r8d0ghmqnpvuejdgrsamla6hqhmnzvju2jaarf5u8ktu0p6yrj3pwwhj5295j6uftk5h5j55r3gs82cyxe44p9snghvfze5qcvk20p9nh27mmw5a88q39hrj0e453vy4lwp0aukdvcjvkpmz9nxj83dj4t95c937fwr4l8rekt2tfz5lssmerqyq9hqm7lfmr2rkt3cpsp6g22sscyp83hzq30fzpw9tlzzr29vyz22tlruv08eu5zkdyf9lq54am7rhsmu2e38j4t7f89qlycqvnfqmz5zz42kkq3zau8pjhqmhwwptpp8m87ngj6a0y9eakk45wm6kccf6wwa6kvyj9wp7dcj2mhs8ha8c40p6rn6j5je9t44mcdffha9zyymuwt3uqfyr4u5a7tky9ry6w9p54fvz257h5pcjd6mzxjc4ewgdp37ltgltzy4zatfgpfw2g6hgsffg83vnv56h03z9qckhyykaztvdrgd9xuruj6qqmh5gftz0w0fr83c2pe5lc2gpvz8jd8rjz09lpsk794jpmw44eyzufzmh5qtcpy2je5mtpr48re3tylhkzsv7skmutzz90yg0c0j9nkclhu9m6ekxm6u9hxqu8pmalv2du2f2ntn427dgu53xz8gwenkgaxauzclfzr67r748xeler5hhkpejzzshnsm2rc96yhhw";
  # created with sudo mkdir -p -m 700 /var/lib/agenix && sudo age-keygen -pq -o /var/lib/agenix/age_pq (no passphrase: agenix decrypts unattended at boot)
  MainDev = "age1pq12ususqhsd8r9w5lp8wqehuja74vu3uxmcr54g9qav4en36jcthyy0er2tdz0g74sgc7k2pekd7yu5uh2v7hl8payzlxqspr3xwzqycp909ljkehkfxlqzegd46t8u3nhwh6cn2axnn8ma0qf3rmvg2gcsqvzzdn9xylqh2t58hkp9rnsxmmxk693nv9lea45cwge479rekz0wamknzna8gy9xk5edveuz423xj3qukuc6a3h3fpyq0r8pe7hkt2aep352jgfh3a9447x3y6pwxp0n9mevzct04yrk4qr2gherdwrxnqsvydqlrm4ekj3rml7p963qpy2l6y537u5vm7gqmr7cnuffjjc074jgg6hxn0g0tg6fyppvz7hn3w99gr3tqwex9y6gdr0p20aq47qzjgyn4fepey52vtw9vwhavy232g84syjj9wu2xyexcaynx40ssfp7ayft2qf02a7dwnzw2vm49pg967mpcakyxcchfc3hw4ckhrk57d3xkh8fp2ps4c94jffmnxq00hk2c4kssxzx0r2qq94nngmjdmn944qps2dj5u28fj69ay3endu0ma2vqvtcqw8a33w27gejnvswf4q5pzt9gr3qpsyl6nh6cpuhx5shxtzcz4qljqdhucguqj2k0kp5hm2scmjvddxtven3scktfjuse6aq99zg4r89rezh6hx2jqm5kf82x27afazhs5pftmncmnfe3ksl3dpvcr3hvxfvw9n06yleq8zfrx28arck8zvhhkeejjzjswpwfklxdgfsvpnc2uxgl4sffealzqkvxrgchah2s9qrv0nwns5jvgwjtpsfpc9vsy9gyh4ytk2a8xjnxehfzvem28ec8sp2sxt9pskfsc842c8hr0280frz4glpykyeftsj8uf6e3ynj7vctt66vdlas63d9scutmrvaje202u8wk6lvqrvfq9npzm9gclqmyn2fukgwgdlf48fkgppjce3dwy6djqqsyeumukk0lfewhzh8wz7vlua8xwkrvqshnmw3muxnclpvw94pr3hhjm2z23v83qkrpuvrp2z3cwzecjj9qf5w873njskgr6kpuuywv437rrfl90482tvsvfa2q4p05edvl8jqvhqmjczpwmfejetkzkq24q8cdrkc2juqf9wgs5sq2ntl04rc2a3xjs9yp0d93pcg3gtjxue74zsxuzdyne04z2f2dgg5mn2892yk7qrd8yhgwqjldv76vkehchv6tv9jh2ust5d972plphpln4vc7qu4sxmudfsmscs6uhtvhhs2vu5zyfwkvdd02q48ns3e5qy9yehvq499qzf0cnq69gsvcpx2uaywsyex25wacx3tsggksuc2wfay4gqyg43wuu8hypr6ayseqs7s0q3wr98ynxgllcfc54vkn3twy59wykrluytp2keeemtscpsu5m0fcajm4n0knqvapm548e2fnnvqg4a7vjtcxv0w4ycq3gh2d6w75slkky5hapv578qs3tvnyuy6t9sau6c978vwz7ds2slyg9asmylufj46t5rpqjzh5t5645d355sttya0dze0eejev0x5v3fgmzxpu6gqsjy78pczxd03kddy24y7x8096ft9n7nqxzvzy8hrp5apj4ze2syx8kkz4m23r3z39kj5jcgk7tv0wscqul264xlj3eh6v2vtf42sgh5guu8ypsdaszulnmhezypp652aehyz6thga5zvez6h04pkajpjqmq40ljmzcchq843ev8afuyzqvtwnk909wg7esrz2xzevh5lutrskd6dx0ygjt0sq20kvssanav56u0jd79xyre0y59mk6hyv490k96wyed2a3ynyv8gjwpfl8g093cq2h4lt2xr0nul6xptvp7tkknu4en68swgp8q6shqy8kgtlthnvvxc5kvlnf";
  # created with age-keygen -pq -o ~/.config/age/wsl_env_data_indexer_pq
  WslEnvDataIndexer = "age1pq1yrk922c904yt54qrjptnepzy2r5jxdd43addk89fjz97ycq5ym58nv6tk7yw9qfc9ja9hu788l48yqku935dkult3x247f4u4luk9jcjkg2hwy5dxc4uzyr5p7f6yvqcfshtjac4xnrqc9w8zextj64m995ay7q833ww39apegjxcf82s0rzeyz7cy7zwcay2ps20438ze2zsr4ytwnxfx3c3q5pfveregsesk9utfmtn99j2hvpk4akwwytrgwc6uwuxgsnrmt8utdmg9pafymfcd44h3n0mt3x48cv4nvfk843z9ufgfsp9s6ysvv63aknke2c8dppa56lme5sx4cc8hjcnyx0e0xtw4v3klej8d32dnt8e2g7n3xqzeyx0zktm8qtk82mxe7cdgr7kavjj24e4ajy99rhswsj9gdrqkusyyyc49esekgmk5vc5uvemqmwptr92ndhjp5wg77wscmf9dkq86u22vnfg62k388upqw89zpyq849wxkt8kzw23j2z2ft9eq59rj6su0g03uc3t9y7cjrkee9glm36tkejqx7ndgelqgpl3jfllmq7f5fjfs9h8wkmv8m6pm5r7sjdnv5j3h9hyujvfd3n77wymec70kj8zxjkfr37ee4w9uedtqtv379r39ftjgk4j7qsdfcxsg6d32r2atkycfmt2z687rsz9yvmgd6fe7ck4awuz6fuxdkllvspk5zwvq22s9mm94kdgnhhntgp99qgkq4q8yfxjgzm2ezezsxy7w68x2fn2chfjfqggvpyc7r6v58zeh6v0cct2cuvvas2v6qcy0ydgumzrkjkptzugcjh6trtlvpvycq27he7dse49dyzvtqfk0yqrv7scgg2p77k7jgdqumvcw5svunztscwguuj9afflmcfnthj5l5d9msf93ncaa20nttttwq4wznn2qkq4hrms40vezgpr9m0h0xhp2unwntjce3485qqv6frk30pt0qfn9ghuvfu3drwpyqvj9jsp4a2mqvs4962p2flg6v0swhz5gxk4x0eef6sfwvu8xph9xl9rruewg3k9e6vsmyaezr5z9nvqccwcpcvqey4s99k4l923sw2wvxsqglkrz6a9dpm4fr3lly4nr5vv85r5murdem0hs6thausut0w9qtg9t858gtdxrfekpun2x8zkst8u5c2a9s0wr80lk6rg9xtwadejfv6yy6a3ymgegst35q3wd3rjccsdsme6hcejdvsge4u7qw5gmlh8fm8a6h5cvqzchdvatmz9rctwn9xwpcsyzfxmxgtsyld3zyn4w2ctgszxgywvx8w4rnhv6ze69r5kqtfn0m0v0ljp8atk9743e8utuhef5mqqr848xt9jansqugx6ytwt2xcxwkg8pvku3akfenjply0dvtgc5l899ls5swl3j4jfs9qxpu9tfflgcuxz98gtwfqvec4nnxhj6z4x2ph2tm8zztf0fe2ek8wlfrqv6s7q54rlmm22evkfpsethsmsefv6cwfh2c20t5sr004vnvtfevxk7fjkyyxg8hgp43f0dqm92nxcvvyqpq2fredf3nfgzqykf58ytkesyp9zeuwt464qffyekqkqv8xdqfn9arglljq7u8c9y9ud7r5fg822zge38fjudx4z3nhszv9n5652jsqnkrypl5jsj29r9l0gucg9tzeptd5scxfxe9n9uejk4n78ts98rh3pgd4y5c7wm2mnu85lvgfh5gyukxxjyy6ecu4jq37mwqp993kp72wt9yfpa9c658c7ynndz5rde6c73ctsm8ctgsf0763hgmweksh3smkutzkynwn5ep5chfrxzv2vdd8864ckm5g2fzfgahpnlweqp2t3d49rjauqzjz99wuh7tlur7l2s7usqgyvxems4fejj0fdq84rdxp5lmlvs6";
in
{
  "bingWebmasterApiKey.age".publicKeys = [
    jakob
    MainServer
  ];
  "changedetectionEnv.age".publicKeys = [
    jakob
    MainServer
  ];
  "dataIndexerJwt.age".publicKeys = [
    jakob
    WslEnvDataIndexer
  ];
  "ddnsToken.age".publicKeys = [
    jakob
    MainServer
  ];
  "deadmanPingEnvMainServer.age".publicKeys = [
    jakob
    MainServer
  ];
  "deadmanPingEnvWslEnvDataIndexer.age".publicKeys = [
    jakob
    WslEnvDataIndexer
  ];
  "dmarcImapPassword.age".publicKeys = [
    jakob
    MainServer
  ];
  "dnsApiCredentials.age".publicKeys = [
    jakob
    MainServer
  ];
  "fritzboxExporterEnv.age".publicKeys = [
    jakob
    MainServer
  ];
  "githubRunnerPat.age".publicKeys = [
    jakob
    MainDev
  ];
  "grafanaAdminPassword.age".publicKeys = [
    jakob
    MainServer
  ];
  "grafanaSecretKeyFile.age".publicKeys = [
    jakob
    MainServer
  ];
  "hashedUserPassword.age".publicKeys = [
    jakob
    MainServer
    WslEnvDataIndexer
  ];
  "hashedUserPasswordChristine.age".publicKeys = [
    jakob
    MainServer
  ];
  "linkwardenEnv.age".publicKeys = [
    jakob
    MainServer
  ];
  "matomoCloudflared.age".publicKeys = [
    jakob
    MainServer
  ];
  "openSeoEnv.age".publicKeys = [
    jakob
    MainServer
  ];
  "paperlessEnv.age".publicKeys = [
    jakob
    MainServer
  ];
  "paperlessPassword.age".publicKeys = [
    jakob
    MainServer
  ];
  "postizEnv.age".publicKeys = [
    jakob
    MainServer
  ];
  "professionalSmtpPassword.age".publicKeys = [
    jakob
    MainServer
  ];
  "resticPassword.age".publicKeys = [
    jakob
    MainServer
  ];
  "s3StorageEnv.age".publicKeys = [
    jakob
    MainServer
  ];
  "sambaPassword.age".publicKeys = [
    jakob
    MainServer
  ];
  "sambaPasswordChristine.age".publicKeys = [
    jakob
    MainServer
  ];
  "searchConsoleServiceAccount.age".publicKeys = [
    jakob
    MainServer
  ];
  "smtpPassword.age".publicKeys = [
    jakob
    MainServer
  ];
  "syncthingGuiPassword.age".publicKeys = [
    jakob
    MainServer
  ];
  "syncthingGuiPasswordMainDev.age".publicKeys = [
    jakob
    MainDev
  ];
  "tailscaleAuthKey.age".publicKeys = [
    jakob
    MainServer
  ];
  "tailscalePolicyCheckEnv.age".publicKeys = [
    jakob
    MainServer
  ];
  "telegramCredentials.age".publicKeys = [
    jakob
    MainServer
  ];
  "teslamateEnv.age".publicKeys = [
    jakob
    MainServer
  ];
  "teslamateEnvABRP.age".publicKeys = [
    jakob
    MainServer
  ];
  "teslamateEnvTelegramBot.age".publicKeys = [
    jakob
    MainServer
  ];
  "teslamateMqttExporterEnv.age".publicKeys = [
    jakob
    MainServer
  ];
  "teslamateMqttPassword.age".publicKeys = [
    jakob
    MainServer
  ];
  "teslamateMqttReaderPassword.age".publicKeys = [
    jakob
    MainServer
  ];
  "umamiAppSecretFile.age".publicKeys = [
    jakob
    MainServer
  ];
  "umamiCloudflared.age".publicKeys = [
    jakob
    MainServer
  ];
  "vaultwardenEnv.age".publicKeys = [
    jakob
    MainServer
  ];
  "watchdogPingUrlMainServer.age".publicKeys = [
    jakob
    MainServer
  ];
}
