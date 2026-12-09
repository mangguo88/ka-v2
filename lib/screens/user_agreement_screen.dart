// ignore_for_file: unused_catch_stack

import 'package:flutter/material.dart';
import 'package:kav2/app/utils/app_utils.dart';
import 'package:kav2/app/utils/assets_utils.dart';
import 'package:kav2/i18n/strings.g.dart';

import 'package:kav2/screens/theme_config.dart';
import 'package:kav2/screens/webview_helper.dart';
import 'package:kav2/screens/widgets/framework.dart';

class UserAgreementScreen extends LasyRenderingStatefulWidget {
  static RouteSettings routeSettings() {
    return const RouteSettings(name: "UserAgreementScreen");
  }

  const UserAgreementScreen({super.key});

  @override
  State<UserAgreementScreen> createState() => _UserAgreementScreenState();
}

class _UserAgreementScreenState
    extends LasyRenderingState<UserAgreementScreen> {
  String _res = "";

  @override
  void initState() {
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    final tcontext = Translations.of(context);
    Size windowSize = MediaQuery.of(context).size;

    String termOfUse = AppUtils.getTermsOfServiceUrl();
    return PopScope(
      canPop: false,
      child: Scaffold(
        appBar: PreferredSize(preferredSize: Size.zero, child: AppBar()),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 20, 18, 0),
            child: Column(
              children: [
                const SizedBox(height: 20),
                Expanded(
                  child: Column(
                    children: [
                      Text(
                        tcontext.UserAgreementScreen.privacyFirst,
                        style: const TextStyle(
                          fontSize: ThemeConfig.kFontSizeListItem,
                          fontWeight: ThemeConfig.kFontWeightListItem,
                        ),
                      ),
                      const SizedBox(height: 20),
                      Container(
                        alignment: Alignment.topCenter,
                        height: windowSize.height * 0.68,
                        child: FutureBuilder(
                          future: getData(),
                          builder:
                              (
                                BuildContext context,
                                AsyncSnapshot<String> snapshot,
                              ) {
                                String data = snapshot.hasData
                                    ? snapshot.data!
                                    : "";
                                return Text.rich(TextSpan(text: data));
                              },
                        ),
                      ),
                      SizedBox(
                        height: 45.0,
                        child: ElevatedButton(
                          autofocus: true,
                          child: Text(
                            tcontext.UserAgreementScreen.agreeAndContinue,
                          ),
                          onPressed: () {
                            Navigator.pop(context);
                          },
                        ),
                      ),
                      const SizedBox(height: 20),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (termOfUse.isNotEmpty) ...[
                            InkWell(
                              child: Text(
                                tcontext.meta.termOfUse,
                                style: const TextStyle(
                                  color: Colors.blueAccent,
                                ),
                              ),
                              onTap: () async {
                                await WebviewHelper.loadUrl(
                                  context,
                                  AppUtils.getTermsOfServiceUrl(),
                                  "termOfUse",
                                  title: tcontext.meta.termOfUse,
                                  useInappWebViewForPC: true,
                                );
                              },
                            ),
                            const SizedBox(width: 60),
                          ],
                          InkWell(
                            child: Text(
                              tcontext.meta.privacyPolicy,
                              style: const TextStyle(color: Colors.blueAccent),
                            ),
                            onTap: () async {
                              // karing-v2：隐私政策改成本地 HTML（aa
                              // 2026-12-09），不再读上游远程 URL。
                              await WebviewHelper.loadLocalHtml(
                                context,
                                "assets/txts/privacy_policy.html",
                                "privacyPolicy",
                                title: tcontext.meta.privacyPolicy,
                              );
                            },
                          ),
                          const SizedBox(width: 60),
                          InkWell(
                            // karing-v2：首次使用通知里加上法律声明（aa
                            // 2026-12-09），与隐私政策并列；名称中文直写，
                            // 未走 i18n（同关于页法律声明）。
                            child: const Text(
                              "法律声明",
                              style: TextStyle(color: Colors.blueAccent),
                            ),
                            onTap: () async {
                              await WebviewHelper.loadLocalHtml(
                                context,
                                "assets/txts/legal_statement.html",
                                "legalStatement",
                                title: "法律声明",
                              );
                            },
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<String> getData() async {
    if (_res.isNotEmpty) {
      return _res;
    }
    final languageCode = WidgetsBinding
        .instance
        .platformDispatcher
        .locale
        .languageCode
        .toLowerCase();
    bool isChinese = languageCode.contains('zh');

    _res = await AssetsUtils.loadUserAgreement(isChinese);
    return _res;
  }
}
