package com.scaffold.system.domain.dto;

public class PostWriteRequest {

    private String postCode;
    private String postName;
    // 避免提交小数时被自动截成整数。
    @com.fasterxml.jackson.databind.annotation.JsonDeserialize(using = SortNumberReader.class)
    private Integer sort;
    private Integer status;
    private String remark;

    public String getPostCode() { return postCode; }
    public void setPostCode(String postCode) { this.postCode = postCode; }
    public String getPostName() { return postName; }
    public void setPostName(String postName) { this.postName = postName; }
    public Integer getSort() { return sort; }
    public void setSort(Integer sort) { this.sort = sort; }
    public Integer getStatus() { return status; }
    public void setStatus(Integer status) { this.status = status; }
    public String getRemark() { return remark; }
    public void setRemark(String remark) { this.remark = remark; }
}
