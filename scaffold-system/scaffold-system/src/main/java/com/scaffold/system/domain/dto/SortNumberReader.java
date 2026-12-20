package com.scaffold.system.domain.dto;

import com.fasterxml.jackson.core.JsonParser;
import com.fasterxml.jackson.core.JsonToken;
import com.fasterxml.jackson.databind.DeserializationContext;
import com.fasterxml.jackson.databind.deser.std.StdDeserializer;
import java.io.IOException;

/** 排序字段只接受整数。避免默认转换把 1.5 截成 1，其他数值参数不受影响。 */
public final class SortNumberReader extends StdDeserializer<Integer> {
    public SortNumberReader() {
        super(Integer.class);
    }

    @Override
    public Integer deserialize(JsonParser parser, DeserializationContext context) throws IOException {
        if (parser.hasToken(JsonToken.VALUE_NUMBER_INT)) return parser.getIntValue();
        // 兼容旧客户端提交的纯数字字符串，超出整数范围时正常提示请求格式错误。
        if (parser.hasToken(JsonToken.VALUE_STRING) && parser.getText().matches("[0-9]+")) {
            try {
                return Integer.valueOf(parser.getText());
            } catch (NumberFormatException ignored) {
                // 由下方统一报错，不用错误的值继续保存。
            }
        }
        return context.reportInputMismatch(Integer.class, "排序须为非负整数");
    }
}
