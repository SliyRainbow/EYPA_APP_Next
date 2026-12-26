import '../../core/network/api_client.dart';

/// Decodes RFC 9457 `application/problem+json` and OAuth 2.0 RFC 6749 errors.
/// Never reflects arbitrary HTML, URLs or untrusted server dumps to the UI.
ApiException nextApiError(int httpStatus, dynamic data) {
  final body = data is Map ? data : const <String, dynamic>{};
  final oauthError = body['error'];
  if (oauthError is String && oauthError.isNotEmpty) {
    final mappedStatus = switch (oauthError) {
      'invalid_grant' || 'invalid_client' => 401,
      'temporarily_unavailable' => httpStatus >= 400 ? httpStatus : 503,
      _ => httpStatus >= 400 ? httpStatus : 400,
    };
    return ApiException(
      _oauthErrors[oauthError] ?? apiStatusError(mappedStatus).message,
      statusCode: mappedStatus,
      errorCode: oauthError,
    );
  }

  final rawCode = body['code'];
  final stringCode = rawCode is String && rawCode.isNotEmpty ? rawCode : null;
  final problemStatus = int.tryParse('${body['status']}');
  final status = httpStatus >= 300
      ? httpStatus
      : (problemStatus != null && problemStatus >= 400 && problemStatus <= 599
            ? problemStatus
            : switch (stringCode) {
                'auth.access_expired' ||
                'auth.refresh_rejected' ||
                'api.authentication_required' => 401,
                'content.rating_restricted' ||
                'interaction.comments_closed' ||
                'api.forbidden' => 403,
                'api.not_found' || 'media.asset_not_found' => 404,
                'api.rate_limited' => 429,
                'system.maintenance_mode' || 'api.unavailable' => 503,
                _ => 400,
              });

  final rawDetail = body['detail'];
  final verifiedDetail = _extractSafeDetail(rawDetail);

  final codedMessage = stringCode == null ? null : _codes[stringCode];
  final isGenericCode =
      stringCode == null || _genericCodes.contains(stringCode);
  final resolvedMessage = isGenericCode
      ? (verifiedDetail ?? codedMessage ?? apiStatusError(status).message)
      : (codedMessage ?? verifiedDetail ?? apiStatusError(status).message);

  return ApiException(
    resolvedMessage,
    statusCode: status,
    errorCode: stringCode,
  );
}

String? _extractSafeDetail(dynamic rawDetail) {
  if (rawDetail is! String) return null;
  final text = rawDetail.trim();
  if (text.length < 2 || text.length > 120) return null;
  if (_safeDetails.contains(text)) return text;
  if (!RegExp(r'[\u4e00-\u9fff]{2,}').hasMatch(text)) return null;
  if (RegExp(r'[<>\r\n\x00-\x1f\x7f\\]').hasMatch(text)) return null;
  if (RegExp(
    r'(?:https?:|//|cookie|token|secret|bearer|password|passwd|select\s|insert\s|update\s|delete\s|exception|stacktrace)',
    caseSensitive: false,
  ).hasMatch(text)) {
    return null;
  }
  return text;
}

const _genericCodes = {
  'api.authentication_required',
  'api.forbidden',
  'api.not_found',
  'api.conflict',
  'api.expired',
  'api.too_large',
  'api.rate_limited',
  'api.unavailable',
  'api.invalid_request',
};

const _oauthErrors = {
  'access_denied': '已取消授权登录',
  'invalid_grant': '授权已过期或已失效，请重新登录',
  'invalid_client': '客户端授权配置无效，请更新客户端后重试',
  'invalid_request': '授权请求参数无效，请重试',
  'invalid_scope': '请求的授权范围无效',
  'unsupported_grant_type': '不支持的授权类型',
  'temporarily_unavailable': '授权服务繁忙，请稍后重试',
};

const _codes = {
  'api.authentication_required': '登录状态已失效，请重新登录',
  'api.forbidden': '当前账号无权执行此操作或查看此内容',
  'api.not_found': '内容不存在或不可访问',
  'api.conflict': '数据已变化，请刷新后重试',
  'api.expired': '操作已过期，请重新开始',
  'api.too_large': '上传内容超过允许大小',
  'api.rate_limited': '请求过于频繁，请稍后重试',
  'api.unavailable': '服务暂不可用，请稍后重试',
  'api.invalid_request': '请求无法处理，请检查输入',
  'auth.access_expired': '登录状态已失效，请重新登录',
  'auth.refresh_rejected': '登录状态已失效，请重新登录',
  'auth.login_required': '请先登录',
  'auth.web_session_required': '该操作仅限在官网网页端完成',
  'auth.invalid_credentials': '账号或密码错误',
  'auth.registration_disabled': '当前已关闭新用户注册',
  'auth.account_disabled': '账号已停用，请联系管理员',
  'auth.username_taken': '用户名已存在，请换一个试试',
  'auth.email_taken': '该邮箱已被占用',
  'auth.account_conflict': '用户名或邮箱已被占用',
  'user.username_change_disabled': '当前不允许修改用户名',
  'profile.unsupported_field': '包含不支持修改的个人资料字段',
  'content.rating_restricted': '此内容受分级限制，请登录或申请相应通行权限',
  'interaction.comments_closed': '评论功能已关闭',
  'media.asset_not_found': '媒体不存在或不可访问',
  'media.preview_unsupported': '此文件不支持在线预览，请下载后查看',
  'media.grant_refresh_required': '媒体位置已变化，请重新打开',
  'media.auth_required': '获取媒体访问许可请先登录',
  'media.grant_required': '请使用媒体访问许可读取文件',
  'media.download_grant_required': '请先申请下载许可',
  'media.invalid_grant': '媒体访问许可请求无效',
  'storage.direct_delivery_required': '存储服务暂不可直接读取，请稍后重试',
  'oauth.invalid_request': '授权请求参数无效，请重新发起登录',
  'oauth.grant_not_found': '未找到对应的应用授权记录',
  'pagination.too_deep': '分页超过允许范围，请增加筛选条件',
  'system.module_disabled': '该功能模块当前未开放',
  'system.maintenance_mode': '站点正在维护中，请稍后访问',
  'content_pass.price_changed': '套餐价格已更新，请刷新后重新确认',
  'content_pass.plan_retired': '该通行证套餐已下架，请刷新后重选',
  'content_pass.shorter_pass_unconfirmed': '升级后有效期将缩短，请勾选确认后提交',
  'content_pass.already_permanent': '当前已持有永久通行证，无需重复开通',
  'content_pass.higher_rating_held': '当前已持有更高等级通行证',
  'content_pass.permanent_lower_held': '当前持有永久低档通行证，暂不支持此变更',
  'content_pass.renewal_limit': '续期时长已达上限',
  'decoration.price_changed': '装扮价格已更新，请刷新后重新确认',
  'commerce.order.already_paid': '该订单已完成支付',
  'commerce.order.price_changed': '商品或运费价格已变动，请重新确认报价',
  'commerce.order.shipment_missing': '订单缺少收货地址信息',
};

const _safeDetails = {
  '请先登录',
  '账号已被封禁，请联系管理员',
  '此内容受分级限制，请登录或申请相应通行权限',
  '评论功能已关闭',
  '此文件不支持在线预览',
  '请求过于频繁，请稍后再试',
};
