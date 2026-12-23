// ignore_for_file: unused_catch_stack

import 'dart:convert';
import 'dart:io';

import 'package:build_info/build_info.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:kav2/app/local_services/vpn_service.dart';
import 'package:kav2/app/modules/auto_update_manager.dart';
import 'package:kav2/app/modules/biz.dart';
import 'package:kav2/app/modules/notice_manager.dart';
import 'package:kav2/app/modules/remote_config_manager.dart';
import 'package:kav2/app/modules/setting_manager.dart';
import 'package:kav2/app/utils/app_utils.dart';
import 'package:kav2/app/utils/file_utils.dart';
import 'package:kav2/app/utils/http_utils.dart';
import 'package:kav2/app/utils/install_referrer_utils.dart';
import 'package:kav2/app/utils/log.dart';
import 'package:kav2/app/utils/path_utils.dart';
import 'package:kav2/app/utils/platform_utils.dart';
import 'package:kav2/app/utils/proxy_conf_utils.dart';
import 'package:kav2/app/utils/singbox_json_utils.dart';
import 'package:kav2/app/utils/url_launcher_utils.dart';
import 'package:kav2/i18n/strings.g.dart';
import 'package:kav2/screens/brand_icon.dart';
import 'package:kav2/screens/dialog_utils.dart';
import 'package:kav2/screens/file_content_viewer_screen.dart';
import 'package:kav2/screens/group_item_creator.dart';
import 'package:kav2/screens/group_item_options.dart';
import 'package:kav2/screens/group_screen.dart';
import 'package:kav2/screens/hash_string_screen.dart';
import 'package:kav2/screens/theme_config.dart';
import 'package:kav2/screens/webview_helper.dart';
import 'package:kav2/screens/widgets/framework.dart';
import 'package:path/path.dart' as path;
import 'package:tuple/tuple.dart';
import 'package:url_launcher/url_launcher.dart';

class AboutScreen extends LasyRenderingStatefulWidget {
  static RouteSettings routeSettings() {
    return const RouteSettings(name: "AboutScreen");
  }

  const AboutScreen({super.key});

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends LasyRenderingState<AboutScreen> {
  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    super.dispose();
    if (SettingManager.getDirty()) {
      SettingManager.save();
    }
  }

  @override
  Widget build(BuildContext context) {
    final tcontext = Translations.of(context);
    Size windowSize = MediaQuery.of(context).size;

    return Scaffold(
      appBar: PreferredSize(preferredSize: Size.zero, child: AppBar()),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(0, 20, 0, 0),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 0, 0, 0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    InkWell(
                      onTap: () => Navigator.pop(context),
                      child: const SizedBox(
                        width: 50,
                        height: 30,
                        child: Icon(Icons.arrow_back_ios_outlined, size: 26),
                      ),
                    ),
                    SizedBox(
                      width: windowSize.width - 50 * 2,
                      child: Text(
                        tcontext.meta.about,
                        textAlign: TextAlign.center,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: ThemeConfig.kFontWeightTitle,
                          fontSize: ThemeConfig.kFontSizeTitle,
                        ),
                      ),
                    ),
                    const SizedBox(width: 50),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              InkWell(
                onDoubleTap: () {
                  SettingManager.getConfig().dev.devMode =
                      !SettingManager.getConfig().dev.devMode;

                  setState(() {});
                },
                child: Stack(
                  children: [
                    // karing-v2：关于页图标也用代码画的 4 号图标，不读
                    // assets/images/app_icon_128.png（旧紫蓝图标，二进制推不上 GitHub）。
                    const BrandIconCore(size: 128),
                    if (SettingManager.getConfig().dev.devMode) ...[
                      Positioned(
                        left: 100,
                        top: 100,
                        child: Icon(Icons.logo_dev, size: 26),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Expanded(
                child: SingleChildScrollView(
                  child: FutureBuilder(
                    future: getGroupOptions(),
                    builder:
                        (
                          BuildContext context,
                          AsyncSnapshot<List<GroupItem>> snapshot,
                        ) {
                          List<GroupItem> data = snapshot.hasData
                              ? snapshot.data!
                              : [];
                          return Column(
                            children: GroupItemCreator.createGroups(
                              context,
                              data,
                            ),
                          );
                        },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<bool> startVPN() async {
    return await Biz.startOrRestartIfDirtyVPN(context, "AboutScreen");
  }

  Future<List<GroupItem>> getGroupOptions() async {
    final tcontext = Translations.of(context);
    var settingConfig = SettingManager.getConfig();
    var dev = settingConfig.dev;
    String termOfUse = AppUtils.getTermsOfServiceUrl();
    List<GroupItem> groupOptions = [];
    String installDate = "";

    if (!Platform.isLinux) {
      try {
        BuildInfoData? buildInfo = await BuildInfo.fromPlatform();
        installDate = buildInfo!.installDate.toString();
        int pos = installDate.indexOf(" ");
        if (pos > 0) {
          installDate = installDate.substring(0, pos);
        }
      } catch (err, stackTrace) {
        Log.w("BuildInfo exception: ${err.toString()}");
      }
    }
    {
      List<GroupItemOptions> options = [
        GroupItemOptions(
          textOptions: GroupItemTextOptions(
            name: tcontext.meta.name,
            text: AppUtils.getName(),
          ),
        ),
        GroupItemOptions(
          textOptions: GroupItemTextOptions(
            name: tcontext.meta.version,
            // karing-v2: show the real package version so each CI
            // workflow run's incremented build number is visible.
            // 点击查看更新、选择要更新的版本（aa 2026-12-23）。
            // 有新版发布时版本号前面显示“更新”二字提示
            // （aa 2026-12-23）。
            text: await () async {
              final version = await AppUtils.getPackgetVersion();
              return NoticeManager.hasNewVersion(version)
                  ? "更新 $version"
                  : version;
            }(),
            onPush: () async {
              await onTapCheckUpdate();
            },
          ),
        ),
        // karing-v2：项目地址移入关于项，显示地址、点击跳转
        // （aa 2026-12-23）。
        GroupItemOptions(
          pushOptions: GroupItemPushOptions(
            name: "项目地址",
            text: "https://github.com/mangguo88/kav2",
            textWidthPercent: 0.62,
            onPush: () async {
              await UrlLauncherUtils.loadUrl(
                "https://github.com/mangguo88/kav2",
                mode: LaunchMode.externalApplication,
              );
            },
          ),
        ),
        GroupItemOptions(
          textOptions: GroupItemTextOptions(
            name: tcontext.AboutScreen.installRefer,
            text: await InstallReferrerUtils.getString(),
          ),
        ),
        if (dev.devMode && installDate.isNotEmpty) ...[
          GroupItemOptions(
            textOptions: GroupItemTextOptions(
              name: tcontext.AboutScreen.installTime,
              text: installDate,
            ),
          ),
        ],
        GroupItemOptions(
          switchOptions: GroupItemSwitchOptions(
            name: tcontext.AboutScreen.checkByProxy,
            switchValue: SettingManager.getConfig().checkByProxy,
            onSwitch: (bool value) async {
              SettingManager.getConfig().checkByProxy = value;
              SettingManager.save();
              setState(() {});
            },
          ),
        ),
      ];

      groupOptions.add(GroupItem(options: options));
    }
    {
      List<GroupItemOptions> options = [
        if (termOfUse.isNotEmpty) ...[
          GroupItemOptions(
            pushOptions: GroupItemPushOptions(
              name: tcontext.meta.termOfUse,
              onPush: () async {
                await WebviewHelper.loadUrl(
                  context,
                  AppUtils.getTermsOfServiceUrl(),
                  "termOfUse",
                  title: tcontext.meta.termOfUse,
                  useInappWebViewForPC: true,
                );
              },
            ),
          ),
        ],
        GroupItemOptions(
          pushOptions: GroupItemPushOptions(
            name: tcontext.meta.privacyPolicy,
            onPush: () async {
              // karing-v2：隐私政策改成本地 HTML（aa 2026-12-09），不再读
              // 上游远程 URL。
              await WebviewHelper.loadLocalHtml(
                context,
                "assets/txts/privacy_policy.html",
                "privacyPolicy",
                title: tcontext.meta.privacyPolicy,
              );
            },
          ),
        ),
        GroupItemOptions(
          pushOptions: GroupItemPushOptions(
            // karing-v2：法律声明与隐私政策拆成两项（aa 2026-12-09）。
            // 名称中文直写，未走 i18n：28 个语言文件都要加 key 再重生成
            // 改动太大，且声明页本身已是中文。
            name: "法律声明",
            onPush: () async {
              await WebviewHelper.loadLocalHtml(
                context,
                "assets/txts/legal_statement.html",
                "legalStatement",
                title: "法律声明",
              );
            },
          ),
        ),
        GroupItemOptions(
          switchOptions: GroupItemSwitchOptions(
            name: tcontext.AboutScreen.disableAppImproveData,
            tips: tcontext.AboutScreen.disableUAReportTip,
            switchValue:
                !(RemoteConfigManager.rejectSentrySubmit() ||
                    SettingManager.getConfig().disableAppImproveData),
            onSwitch: RemoteConfigManager.rejectSentrySubmit()
                ? null
                : (bool value) async {
                    SettingManager.getConfig().disableAppImproveData = !value;
                    SettingManager.save();
                    setState(() {});
                  },
          ),
        ),
      ];
      groupOptions.add(GroupItem(options: options));
    }

    List<GroupItemOptions> options = [
      GroupItemOptions(
        pushOptions: GroupItemPushOptions(
          name: tcontext.AboutScreen.devOptions,
          onPush: () async {
            onTapDevOptions();
          },
        ),
      ),
    ];
    groupOptions.add(GroupItem(options: options));

    return groupOptions;
  }


  // karing-v2：点版本行查看更新（aa 2026-12-23）：查自己仓库
  // kav2 的 Releases 列表，选一个版本点开去下载更新；还没有
  // Release 或查不到时提示，并可直接去 Releases 页。
  Future<void> onTapCheckUpdate() async {
    DialogUtils.showLoadingDialog(context, text: "正在检查更新…");
    List<Map<String, String>> releases = [];
    try {
      const apiUrl =
          "https://api.github.com/repos/mangguo88/kav2/releases?per_page=10";
      for (var port in await VPNService.getPortsByPrefer(false)) {
        final response = await HttpUtils.httpGetRequest(
          apiUrl,
          port,
          {"Accept": "application/vnd.github+json"},
          const Duration(seconds: 10),
          "KAV2",
          null,
        );
        if (response.error != null) {
          continue;
        }
        final decoded = jsonDecode(response.data ?? "");
        if (decoded is List) {
          for (var item in decoded) {
            if (item is Map) {
              final tag = (item["tag_name"] ?? "").toString();
              final name = (item["name"] ?? "").toString();
              final url = (item["html_url"] ?? "").toString();
              if (tag.isNotEmpty && url.isNotEmpty) {
                releases.add({
                  "label": name.isNotEmpty && name != tag
                      ? "$tag  $name"
                      : tag,
                  "url": url,
                });
              }
            }
          }
        }
        break;
      }
    } catch (err, _) {
      Log.w("AboutScreen.onTapCheckUpdate exception ${err.toString()}");
    }
    if (!mounted) {
      return;
    }
    Navigator.pop(context);
    final current = await AppUtils.getPackgetVersion();
    if (!mounted) {
      return;
    }
    await showDialog<void>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text("查看更新"),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text("当前版本：$current"),
                const SizedBox(height: 12),
                if (releases.isEmpty)
                  const Text("暂未查到已发布的版本，可以去项目地址查看。")
                else ...[
                  const Text("选择要更新的版本："),
                  const SizedBox(height: 8),
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: releases.length,
                      itemBuilder: (context, index) {
                        return ListTile(
                          dense: true,
                          title: Text(releases[index]["label"]!),
                          trailing: const Icon(Icons.open_in_new, size: 18),
                          onTap: () async {
                            Navigator.pop(context);
                            await UrlLauncherUtils.loadUrl(
                              releases[index]["url"]!,
                              mode: LaunchMode.externalApplication,
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                Navigator.pop(context);
                await UrlLauncherUtils.loadUrl(
                  "https://github.com/mangguo88/kav2/releases",
                  mode: LaunchMode.externalApplication,
                );
              },
              child: const Text("前往项目地址"),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text("关闭"),
            ),
          ],
        );
      },
    );
  }

  void onTapDevOptions() async {
    final tcontext = Translations.of(context);
    var settingConfig = SettingManager.getConfig();
    var dev = settingConfig.dev;

    Future<List<GroupItem>> getOptions(
      BuildContext context,
      SetStateCallback? setstate,
    ) async {
      List<GroupItemOptions> options = [
        GroupItemOptions(
          pushOptions: GroupItemPushOptions(
            name: tcontext.AboutScreen.viewFilsContent,
            onPush: () async {
              Navigator.push(
                context,
                MaterialPageRoute(
                  settings: FileContentViewerScreen.routeSettings(),
                  builder: (context) => const FileContentViewerScreen(),
                ),
              );
            },
          ),
        ),
        if (PlatformUtils.isPC()) ...[
          GroupItemOptions(
            pushOptions: GroupItemPushOptions(
              name: tcontext.meta.openDir,
              onPush: () async {
                await FileUtils.openDirectory(await PathUtils.profileDir());
              },
            ),
          ),
        ],
      ];

      List<GroupItemOptions> options0 = [
        GroupItemOptions(
          pushOptions: GroupItemPushOptions(
            name: tcontext.AboutScreen.useOriginalSBProfile,
            text: path.basename(settingConfig.originSBProfile),
            textWidthPercent: 0.4,
            onPush: () async {
              await onTapUseOriginSBProfile();
            },
          ),
        ),
      ];

      List<Tuple2<String?, String>>? tupleStrings = SingboxLogLevel.names().map(
        (e) {
          if (e == SingboxLogLevel.disable.name) {
            return Tuple2<String?, String>(e, tcontext.meta.disable);
          }
          return Tuple2<String?, String>(e, e);
        },
      ).toList();
      List<GroupItemOptions> options1 = [
        GroupItemOptions(
          stringPickerOptions: GroupItemStringPickerOptions(
            name: tcontext.AboutScreen.logLevel,
            selected: SingboxLogLevel.names().contains(dev.logLevel)
                ? dev.logLevel
                : SingboxLogLevel.error.name,
            tupleStrings: tupleStrings,
            onPicker: (String? selected) async {
              dev.logLevel = selected ?? dev.logLevel;
              SettingManager.setDirty(true);
            },
          ),
        ),
      ];

      List<GroupItemOptions> options2 = [
        GroupItemOptions(
          switchOptions: GroupItemSwitchOptions(
            name: tcontext.AboutScreen.enablePprof,
            tips:
                "${tcontext.meta.port}:${SettingConfigItemDev.pprofPortDefault}",
            switchValue:
                settingConfig.dev.pprofPort ==
                SettingConfigItemDev.pprofPortDefault,
            onSwitch: (bool value) async {
              settingConfig.dev.pprofPort = value
                  ? SettingConfigItemDev.pprofPortDefault
                  : 0;
              SettingManager.setDirty(true);
              setState(() {});
            },
          ),
        ),
        if (settingConfig.dev.pprofPort != 0) ...[
          GroupItemOptions(
            switchOptions: GroupItemSwitchOptions(
              name: tcontext.AboutScreen.allowRemoteAccessPprof,
              switchValue: settingConfig.dev.allowRemoteAccessPprof,
              onSwitch: (bool value) async {
                settingConfig.dev.allowRemoteAccessPprof = value;
                SettingManager.setDirty(true);
                setState(() {});
              },
            ),
          ),
          GroupItemOptions(
            pushOptions: GroupItemPushOptions(
              name: tcontext.AboutScreen.pprofPanel,
              onPush: () async {
                bool ok = await startVPN();
                if (!ok) {
                  return;
                }
                if (!context.mounted) {
                  return;
                }
                await UrlLauncherUtils.loadUrl(
                  "http://127.0.0.1:${settingConfig.dev.pprofPort}/debug/pprof/",
                );
              },
            ),
          ),
        ],
      ];

      List<GroupItemOptions> options3 = [
        GroupItemOptions(
          switchOptions: GroupItemSwitchOptions(
            name: tcontext.AboutScreen.allowRemoteAccessHtmlBoard,
            switchValue: settingConfig.dev.allowRemoteAccessHtmlBoard,
            onSwitch: (bool value) async {
              settingConfig.dev.allowRemoteAccessHtmlBoard = value;
              SettingManager.setDirty(true);
              setState(() {});
            },
          ),
        ),
      ];

      if (!dev.devMode) {
        return [
          GroupItem(options: options),
          GroupItem(options: options1),
          GroupItem(options: options2),
          GroupItem(options: options3),
        ];
      }

      List<GroupItemOptions> options4 = [];
      if (Platform.isWindows) {
        options4.add(
          GroupItemOptions(
            pushOptions: GroupItemPushOptions(
              name: "Hash String",
              onPush: () async {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    settings: HashStringScreen.routeSettings(),
                    builder: (context) => const HashStringScreen(),
                  ),
                );
              },
            ),
          ),
        );
      }

      return [
        GroupItem(options: options),
        GroupItem(options: options0),
        GroupItem(options: options1),
        GroupItem(options: options2),
        GroupItem(options: options3),
        GroupItem(options: options4),
      ];
    }

    await Navigator.push(
      context,
      MaterialPageRoute(
        settings: GroupScreen.routeSettings("devOptions"),
        builder: (context) => GroupScreen(
          title: tcontext.AboutScreen.devOptions,
          getOptions: getOptions,
        ),
      ),
    );
    setState(() {});
  }

  void onTapAutoUpdateChannel() async {
    final tcontext = Translations.of(context);

    Future<List<GroupItem>> getOptions(
      BuildContext context,
      SetStateCallback? setstate,
    ) async {
      List<GroupItemOptions> options = [];

      for (var channel in AutoUpdateManager.updateChannels()) {
        options.add(
          GroupItemOptions(
            textOptions: GroupItemTextOptions(
              name: channel,
              text: "",
              onPush: () async {
                if (SettingManager.getConfig().autoUpdateChannel == channel) {
                  return;
                }
                SettingManager.getConfig().autoUpdateChannel = channel;

                AutoUpdateManager.updateChannelChanged();
                Navigator.pop(context);
              },
            ),
          ),
        );
      }
      return [GroupItem(options: options)];
    }

    await Navigator.push(
      context,
      MaterialPageRoute(
        settings: GroupScreen.routeSettings("versionChannel"),
        builder: (context) => GroupScreen(
          title: tcontext.AboutScreen.versionChannel,
          getOptions: getOptions,
        ),
      ),
    );
    setState(() {});
  }

  Future<void> onTapUseOriginSBProfile() async {
    if (SettingManager.getConfig().originSBProfile.isNotEmpty) {
      bool? ok = await DialogUtils.showConfirmDialog(context, "Clear ?");
      if (ok == true) {
        SettingManager.getConfig().originSBProfile = "";
        setState(() {});
        SettingManager.setDirty(true);
      }

      return;
    }
    try {
      List<String> extensions = ["json"];
      FilePickerResult? result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: extensions,
      );
      if (result != null) {
        String filePath = result.files.first.path!;
        String ext = path.extension(filePath).replaceAll('.', '').toLowerCase();
        if (!extensions.contains(ext)) {
          return;
        }
        var file = File(filePath);
        String content = await file.readAsString();
        ServerConfigGroupItem proxyItem = ServerConfigGroupItem();
        List<ServerDiversionGroupRuleSetItem> rulesetItems = [];
        TransExceptionAndUnsupport eu = TransExceptionAndUnsupport();

        var cresult = SingboxJsonUtils.tryConvert(
          content,
          proxyItem,
          rulesetItems,
          null,
          eu,
        );
        if (cresult.error != null) {
          if (!mounted) {
            return;
          }
          DialogUtils.showAlertDialog(
            context,
            cresult.error!.message.toString(),
            showCopy: true,
            showFAQ: true,
            withVersion: true,
          );
          return;
        }
        SettingManager.getConfig().originSBProfile = filePath;
        setState(() {});
        SettingManager.setDirty(true);
      }
    } catch (err, stacktrace) {
      if (!mounted) {
        return;
      }
      DialogUtils.showExceptionDialog(context, err, stacktrace);
    }
  }
}
