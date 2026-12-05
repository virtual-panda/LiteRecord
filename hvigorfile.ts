import { appTasks } from '@ohos/hvigor-ohos-plugin';

// 签名材料不在这里注入。
// DevEco Studio 26.0.1 起，hvigor 会读工程目录下的 .sign/sign-config.json5，
// 同名签名方案的优先级高于 build-profile.json5。
// 该文件已 gitignore，照着 signing.example.json5 填一份即可。
export default {
  system: appTasks, /* Built-in plugin of Hvigor. It cannot be modified. */
  plugins: []       /* Custom plugin to extend the functionality of Hvigor. */
}
